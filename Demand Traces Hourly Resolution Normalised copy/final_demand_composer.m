function final_demand_composer()
% FINAL_DEMAND_COMPOSER for partial V2G
% Sum final EV demand (composite_MW) into the state's withoutEV baseline.
%
% Input layout (run from "Demand Traces Hourly Resolution Normalised copy"):
%   {STATE}_RefYear_2023_STEP_CHANGE_POE10_withoutEV.csv
%   {STATE}_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_partial_v2g/   (per state)
%       {SCENARIO}/
%           {STATE}_..._{SCENARIO}_Vflex_scaled_{50|75|100}_composite_MW.csv
%
% Output (written into each scenario folder):
%   {STATE}_RefYear_2023_STEP_CHANGE_POE10_withEV_{SCENARIO}_Vflex_scaled_{X}_MW.csv

clc;
root = pwd;
scales = [50 75 100];

% Find all state-level partial V2G folders under current directory
stateDirs = dir(fullfile(root, '*_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_partial_v2g'));
stateDirs = stateDirs([stateDirs.isdir]);
assert(~isempty(stateDirs), 'No "*_EV_normalised_partial_v2g" folders found under: %s', root);

for sd = 1:numel(stateDirs)
    statePath = fullfile(stateDirs(sd).folder, stateDirs(sd).name);

    % Parse STATE token (e.g., NSW, QLD, VIC, SA, TAS)
    tok = regexp(stateDirs(sd).name, '^([A-Z]{2,3})_RefYear_2023_', 'tokens', 'once');
    if isempty(tok)
        warning('Skip: cannot parse state name from "%s"', stateDirs(sd).name);
        continue;
    end
    statename = tok{1};

    % Load state's withoutEV baseline from the parent folder
    withoutEVfile = fullfile(root, sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_withoutEV.csv', statename));
    if ~isfile(withoutEVfile)
        warning('[%s] withoutEV file not found: %s', statename, withoutEVfile);
        continue;
    end
    Tbase = read_ev_table_keepMW(withoutEVfile);
    baseDataCols = 4:min(27, width(Tbase));
    baseHourNames = Tbase.Properties.VariableNames(baseDataCols);

    % Scenario folders (3p1_..., 3p2_..., etc.)
    scenDirs = dir(fullfile(statePath, '3p*'));
    scenDirs = scenDirs([scenDirs.isdir]);
    if isempty(scenDirs)
        warning('No scenario folders under: %s', statePath);
        continue;
    end

    fprintf('\n[%s] Baseline loaded: %s\n', statename, withoutEVfile);

    for k = 1:numel(scenDirs)
        scenName = scenDirs(k).name; % e.g., 3p1_solar_soak_evening_v2g
        scenPath = fullfile(scenDirs(k).folder, scenName);

        basePrefix = sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_%s_', ...
                             statename, scenName);

        for sc = scales
            compMW = fullfile(scenPath, sprintf('%sVflex_scaled_%d_composite_MW.csv', basePrefix, sc));
            if ~isfile(compMW)
                warning('[%s | %s | %d%%] Missing composite MW file: %s', statename, scenName, sc, compMW);
                continue;
            end

            % Load composite MW
            Tcomp = read_ev_table_keepMW(compMW);
            compDataCols = 4:min(27, width(Tcomp));

            % ---- Align by YEAR, MONTH, DAY (inner intersection) ----
            ymdBase = Tbase{:,1:3};
            ymdComp = Tcomp{:,1:3};
            [commonYMD, ia, ib] = intersect(ymdBase, ymdComp, 'rows');

            if isempty(commonYMD)
                warning('[%s | %s | %d%%] No overlapping dates between withoutEV and composite.', statename, scenName, sc);
                continue;
            end

            baseAligned = Tbase{ia, baseDataCols};
            compAligned = Tcomp{ib, compDataCols};

            % Sanity: columns = 24 hours?
            if size(baseAligned,2) < 24 || size(compAligned,2) < 24
                warning('[%s | %s | %d%%] Expected at least 24 hourly columns after alignment.', statename, scenName, sc);
                continue;
            end
            baseAligned = baseAligned(:,1:24);
            compAligned = compAligned(:,1:24);

            % ---- Sum to get withEV ----
            withEV = baseAligned + compAligned;

            % Build output table with same header format (YEAR,MONTH,DAY + 24 hours)
            Tout = array2table(withEV, 'VariableNames', baseHourNames(1:24));
            Tout = addvars(Tout, commonYMD(:,1), commonYMD(:,2), commonYMD(:,3), 'Before', 1);
            Tout.Properties.VariableNames(1:3) = {'YEAR','MONTH','DAY'};

            % Save in scenario folder
            outCsv = fullfile(scenPath, ...
                sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_withEV_%s_Vflex_scaled_%d_MW.csv', ...
                        statename, scenName, sc));
            writetable(Tout, outCsv);
            fprintf('  [+] Saved withEV: %s\n', outCsv);
        end
    end
end

fprintf('\nAll done.\n');

end % end main

%% helper
function T = read_ev_table_keepMW(fp)
% Read a MW (or normalised) CSV: YEAR, MONTH, DAY, then 24 hourly cols.
% Trim any leading junk rows:
%  - NaN/zero/non-integer YEAR/MONTH/DAY
%  - OR all 24 hourly values are zero (common "dummy" row)

    T = readtable(fp);
    if width(T) < 27
        error('Expected Year,Month,Day + 24 hours (>=27 cols): %s', fp);
    end
    T.Properties.VariableNames(1:3) = {'YEAR','MONTH','DAY'};

    dataCols = 4:min(27, width(T));

    % Drop any number of bad leading rows
    while height(T) >= 1
        y = T{1,1}; m = T{1,2}; d = T{1,3};
        badDate = any(isnan([y m d])) || any([y m d] <= 0) ...
               || any(abs([y m d] - round([y m d])) > 1e-9);

        % Also treat a full-zero hourly row as junk
        rowHours = T{1, dataCols(1:24)};
        allZeroHours = all(rowHours == 0 | isnan(rowHours));

        if ~(badDate || allZeroHours)
            break; % first good row found
        end

        T(1,:) = [];
        fprintf('  [trim] Dropped leading junk row in: %s\n', fp);
    end

    if height(T) < 7
        warning('After trimming, fewer than 7 rows remain: %s', fp);
    end
end

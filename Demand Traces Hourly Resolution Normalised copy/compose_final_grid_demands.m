function compose_final_grid_demands()
% Compose final grid demand = withoutEV + EV_trace (controlled or partial-V2G)
% Writes results into the MAIN folder to avoid digging into subfolders.
%
% Layout expected (run from the main "Demand Traces Hourly Resolution Normalised copy"):
%   {STATE}_RefYear_2023_STEP_CHANGE_POE10_withoutEV.csv
%   {STATE}_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_reshapedCharging/
%       {STATE}_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_{scenarioToken}_MW.csv
%   {STATE}_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_partial_v2g/{SCENARIO}/
%       {STATE}_..._{SCENARIO}_Vflex_scaled_{50|75|100}_composite_MW.csv
%
% Outputs (ALL saved in the MAIN folder):
%   {STATE}_{SCENARIO}_controlled_demand_MW_final.csv
%   {STATE}_{SCENARIO}_Vflex_scaled_{50|75|100}_demand_MW_final.csv

clc;
root   = pwd;
scales = [50 75 100];

% Find state V2G folders
stateDirs = dir(fullfile(root, '*_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_partial_v2g'));
stateDirs = stateDirs([stateDirs.isdir]);
assert(~isempty(stateDirs), 'No "*_EV_normalised_partial_v2g" folders found under: %s', root);

for sd = 1:numel(stateDirs)
    v2gStatePath = fullfile(stateDirs(sd).folder, stateDirs(sd).name);

    % Parse state token
    tok = regexp(stateDirs(sd).name, '^([A-Z]{2,3})_RefYear_2023_', 'tokens', 'once');
    if isempty(tok), warning('Skip (cannot parse state): %s', stateDirs(sd).name); continue; end
    state = tok{1};

    % Load withoutEV baseline (MW) from the MAIN folder
    withoutEVfile = fullfile(root, sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_withoutEV.csv', state));
    if ~isfile(withoutEVfile)
        warning('[%s] Missing withoutEV file: %s', state, withoutEVfile);
        continue;
    end
    Tbase = read_table_keepMW(withoutEVfile);

    % Controlled-charging folder
    ccFolder = fullfile(root, sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_reshapedCharging', state));
    if ~isfolder(ccFolder)
        warning('[%s] Missing reshapedCharging folder: %s', state, ccFolder);
        continue;
    end

    % Scenario folders (under V2G path)
    scenDirs = dir(fullfile(v2gStatePath, '3p*'));
    scenDirs = scenDirs([scenDirs.isdir]);
    if isempty(scenDirs)
        warning('No scenario folders under: %s', v2gStatePath);
        continue;
    end

    fprintf('\n[%s] Baseline loaded: %s\n', state, withoutEVfile);

    for k = 1:numel(scenDirs)
        scenName = scenDirs(k).name;       % e.g., 3p1_solar_soak_evening_v2g
        scenPathV2G = fullfile(scenDirs(k).folder, scenName);

        % ---------- A) Controlled charging (MW) ----------
        ccCsv = find_cc_csv(ccFolder, state, scenName);
        if ~isempty(ccCsv)
            Tctrl = read_table_keepMW(ccCsv);
            [Tb, Tc] = align_by_date(Tbase, Tctrl);
            finalCtrl = Tb{:, 4:27} + Tc{:, 4:27};
            Tout = make_out_table(Tb(:,1:3), finalCtrl, Tb.Properties.VariableNames(4:27));
            outCtrl = fullfile(root, sprintf('%s_%s_controlled_demand_MW_final.csv', state, scenName));
            writetable(Tout, outCtrl);
            fprintf('  [+] %s\n', outCtrl);
        else
            warning('[%s | %s] Controlled (MW) CSV not found in: %s', state, scenName, ccFolder);
        end

        % ---------- B) Partial V2G composite (MW) for each scale ----------
        v2gPrefix = sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_%s_', state, scenName);
        for sc = scales
            v2gMW = fullfile(scenPathV2G, sprintf('%sVflex_scaled_%d_composite_MW.csv', v2gPrefix, sc));
            if ~isfile(v2gMW)
                warning('[%s | %s | %d%%] Missing V2G composite (MW): %s', state, scenName, sc, v2gMW);
                continue;
            end
            Tv2g = read_table_keepMW(v2gMW);
            [Tb, Tv] = align_by_date(Tbase, Tv2g);
            finalV2G = Tb{:, 4:27} + Tv{:, 4:27};
            Tout = make_out_table(Tb(:,1:3), finalV2G, Tb.Properties.VariableNames(4:27));
            outV2G = fullfile(root, sprintf('%s_%s_Vflex_scaled_%d_demand_MW_final.csv', state, scenName, sc));
            writetable(Tout, outV2G);
            fprintf('  [+] %s\n', outV2G);
        end
    end
end

fprintf('\nAll done.\n');

end % ===== main =====


% ======================= Helpers =======================

function fp = find_cc_csv(ccFolder, state, scenName)
% Map V2G folder names -> coordinated-charging tokens used in reshapedCharging.
    map = containers.Map( ...
        {'3p1_solar_soak_evening_v2g', ...
         '3p2_peak_clipping', ...
         '3p3_pv_firming_ramp', ...
         '3p4_workplace_day_evening_discharge', ...
         '3p5_night_valley_morning_discharge', ...
         '3p6_near_optimal_flattening'}, ...
        {'solar_soak_evening_v2g', ...
         'peak_clipping', ...
         'pv_firming_ramp', ...
         'workplace_daytime', ...
         'night_valley_morning_support', ...
         'near_optimal_flattening'} );

    candidates = strings(0);
    if isKey(map, scenName)
        token = map(scenName);
        candidates(end+1) = sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_%s_MW.csv', state, token);
    end
    scenNo3p = regexprep(scenName, '^3p\\d+_', '');
    candidates(end+1) = sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_%s_MW.csv', state, scenNo3p);
    candidates(end+1) = sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_%s_MW.csv', state, scenName);

    for i = 1:numel(candidates)
        testfp = fullfile(ccFolder, candidates(i));
        if isfile(testfp), fp = testfp; return; end
    end

    wildcard = dir(fullfile(ccFolder, ...
        sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_EV_normalised*%s*_MW.csv', state, scenNo3p)));
    if ~isempty(wildcard)
        fp = fullfile(wildcard(1).folder, wildcard(1).name);
        return;
    end

    fp = '';
end

function T = read_table_keepMW(fp)
% Read MW table (YEAR,MONTH,DAY + 24 hours) and trim obviously bad leading rows.
    T = readtable(fp);
    if width(T) < 27
        error('Expected YEAR,MONTH,DAY + 24 hours (>=27): %s', fp);
    end
    T.Properties.VariableNames(1:3) = {'YEAR','MONTH','DAY'};
    dataCols = 4:min(27, width(T));
    while height(T) >= 1
        y = T{1,1}; m = T{1,2}; d = T{1,3};
        badDate = any(isnan([y m d])) || any([y m d] <= 0) ...
               || any(abs([y m d] - round([y m d])) > 1e-9);
        rowH = T{1, dataCols(1:24)};
        allZero = all(rowH == 0 | isnan(rowH));
        if ~(badDate || allZero), break; end
        T(1,:) = []; fprintf('  [trim] Dropped leading junk row in: %s\n', fp);
    end
end

function [T1, T2] = align_by_date(Ta, Tb)
% Inner-join by YEAR,MONTH,DAY; keep overlapping dates and same hour columns.
    h1 = 4:min(27, width(Ta));
    h2 = 4:min(27, width(Tb));
    hN = min(length(h1), length(h2));
    [~, ia, ib] = intersect(Ta{:,1:3}, Tb{:,1:3}, 'rows');
    T1 = Ta(ia, [1:3, 4:(3+hN)]);
    T2 = Tb(ib, [1:3, 4:(3+hN)]);
    T1.Properties.VariableNames(1:3) = {'YEAR','MONTH','DAY'};
    T2.Properties.VariableNames(1:3) = {'YEAR','MONTH','DAY'};
end

function Tout = make_out_table(ymdTbl, hourMatrix, hourNames)
% Build output table with YEAR/MONTH/DAY + 24 hour columns.
    Tout = array2table(hourMatrix, 'VariableNames', hourNames(1:24));
    Tout = addvars(Tout, ymdTbl{:,1}, ymdTbl{:,2}, ymdTbl{:,3}, 'Before', 1);
    Tout.Properties.VariableNames(1:3) = {'YEAR','MONTH','DAY'};
end

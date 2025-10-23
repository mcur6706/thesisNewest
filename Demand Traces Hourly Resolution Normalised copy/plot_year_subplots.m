function plot_year_subplots()
% Plot first-week subplots (2025, 2030, 2050) for each state/scenario/participation.
% Run this from the folder that contains the "*_EV_normalised_partial_v2g" state folders.
%
% Prefers MW composites:
%   {STATE}_..._{SCENARIO}_Vflex_scaled_{X}_composite_MW.csv
% Falls back to normalised composites:
%   {STATE}_..._{SCENARIO}_Vflex_scaled_{X}_composite.csv
%
% Writes PNGs beside the inputs with:
%   ..._composite_MW_firstweek_2025_2030_2050.png
%   or
%   ..._composite_normalised_firstweek_2025_2030_2050.png

clc;
root = pwd;
scales = [50 75 100];
yearsToPlot = [2025 2030 2050];

% Find state-level partial V2G folders
stateDirs = dir(fullfile(root, '*_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_partial_v2g'));
stateDirs = stateDirs([stateDirs.isdir]);
assert(~isempty(stateDirs), 'No "*_EV_normalised_partial_v2g" folders found under: %s', root);

for sd = 1:numel(stateDirs)
    statePath = fullfile(stateDirs(sd).folder, stateDirs(sd).name);

    % Parse state token (NSW/QLD/VIC/etc.)
    tok = regexp(stateDirs(sd).name, '^([A-Z]{2,3})_RefYear_2023_', 'tokens', 'once');
    if isempty(tok)
        warning('Skip state folder (cannot parse state): %s', stateDirs(sd).name);
        continue;
    end
    statename = tok{1};

    % Scenario subfolders (3p1_..., 3p2_..., etc.)
    scenDirs = dir(fullfile(statePath, '3p*'));
    scenDirs = scenDirs([scenDirs.isdir]);
    if isempty(scenDirs)
        warning('No scenario folders under: %s', statePath);
        continue;
    end

    for k = 1:numel(scenDirs)
        scenName = scenDirs(k).name;
        scenPath = fullfile(scenDirs(k).folder, scenName);

        basePrefix = sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_%s_', ...
                              statename, scenName);

        for sc = scales
            % Prefer MW composite, else normalised
            fMW  = fullfile(scenPath, sprintf('%sVflex_scaled_%d_composite_MW.csv', basePrefix, sc));
            fnrm = fullfile(scenPath, sprintf('%sVflex_scaled_%d_composite.csv',    basePrefix, sc));

            usingMW = false;
            if isfile(fMW)
                T = read_ev_table_simple(fMW);
                yLabelStr = 'Power (MW)';
                yIsNormalised = false;
                outTag = 'MW';
                srcCsv = fMW;
            elseif isfile(fnrm)
                T = read_ev_table_simple(fnrm);
                yLabelStr = 'EV fleet power (normalised)';
                yIsNormalised = true;
                outTag = 'normalised';
                srcCsv = fnrm;
            else
                warning('[%s | %s | %d%%] No composite CSV found (MW or normalised).', statename, scenName, sc);
                continue;
            end
            usingMW = ~yIsNormalised;

            % Build first-week vectors for each requested year
            weekVecs = cell(1, numel(yearsToPlot));
            yearLabels = strings(1, numel(yearsToPlot));
            try
                for yi = 1:numel(yearsToPlot)
                    [wYear, usedYear] = firstweek_vector_by_year(T, yearsToPlot(yi));
                    weekVecs{yi} = wYear;
                    yearLabels(yi) = sprintf('%d', usedYear);
                end
            catch ME
                warning('[%s | %s | %d%%] Could not extract yearly weeks from: %s\n  -> %s', ...
                        statename, scenName, sc, srcCsv, ME.message);
                continue;
            end

            % Plot subplots
            fig = figure('Visible','off');
            for yi = 1:numel(yearsToPlot)
                subplot(3,1,yi);
                plot(weekVecs{yi}, 'LineWidth', 1.6);
                grid on; box on;
                xlabel('Hour of first week (1–168)');
                ylabel(yLabelStr);
                title(sprintf('%s week (first 168h)', yearLabels(yi)));
                if yIsNormalised
                    ylim([-0.01 0.01]); yticks(-0.01:0.005:0.01);
                end
            end
            sgtitle(sprintf('%s | %s | Vflex %d%% (%s)', ...
                    statename, strrep(scenName,'_','\_'), sc, outTag));

            % Save PNG beside the CSVs
            pngOut = fullfile(scenPath, ...
                sprintf('%sVflex_scaled_%d_composite_%s_firstweek_2025_2030_2050.png', basePrefix, sc, outTag));
            exportgraphics(fig, pngOut, 'Resolution', 150);
            close(fig);
            fprintf('Saved: %s\n', pngOut);
        end
    end
end

fprintf('\nAll done.\n');

end % end of main function

% ----------------- Helpers (keep in SAME FILE, after main) -----------------

function T = read_ev_table_simple(fp)
% Read a composite CSV (MW or normalised). Standardise YEAR/MONTH/DAY headers.
% If the first row is junk (NaN date), drop it. We DO NOT drop by magnitude for MW.

    T = readtable(fp);

    if width(T) < 27
        error('Expected Year,Month,Day + 24 hours (>=27 cols): %s', fp);
    end
    T.Properties.VariableNames(1:3) = {'YEAR','MONTH','DAY'};

    % Drop a clearly bogus first row (e.g., NaN dates) if present
    if height(T) >= 1
        y = T{1,1}; m = T{1,2}; d = T{1,3};
        badDate = any(isnan([y m d])) || any([y m d] <= 0) ...
               || any(abs([y m d] - round([y m d])) > 1e-9);
        if badDate
            T(1,:) = [];
            fprintf('  [trim] Dropped leading junk row in: %s\n', fp);
        end
    end
end

function [w, usedYear] = firstweek_vector_by_year(T, targetYear)
% Return 168x1 vector for the first 7 days of targetYear (or nearest available).
% Table columns: YEAR, MONTH, DAY, then 24 hourly values (1..24) starting at col 4.

    dataCols = 4:min(27, width(T));
    years = T{:,1};

    if any(years == targetYear)
        usedYear = targetYear;
    else
        uy = unique(years(~isnan(years)));
        if isempty(uy)
            error('No valid YEAR values found.');
        end
        [~, idx] = min(abs(uy - targetYear));
        usedYear = uy(idx);
    end

    idxYear = find(years == usedYear);
    if numel(idxYear) < 7
        error('Year %d has fewer than 7 rows (days).', usedYear);
    end

    block = T{idxYear(1:7), dataCols(1:24)};  % 7x24
    w = reshape(block.', [], 1);              % 168x1
end

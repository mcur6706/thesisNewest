



%% make_composites_and_snapshots.m
% Build composite = mobility + scaled Vflex for each state/scenario/scale.
% Then denormalise each composite to MW using the state's raw EV trace
% global maximum from the parent folder.

clear; clc;
root = pwd;

% Find all state-level partial-v2g folders
stateDirs = dir(fullfile(root, '*_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_partial_v2g'));
stateDirs = stateDirs([stateDirs.isdir]);

if isempty(stateDirs)
    error('No "*_EV_normalised_partial_v2g" state folders found under: %s', root);
end

scales = [50, 75, 100];

for sd = 1:numel(stateDirs)
    statePath = fullfile(stateDirs(sd).folder, stateDirs(sd).name);

    % Parse STATE from folder name: e.g. "NSW_RefYear_2023_STEP_CHANGE_..."
    tok = regexp(stateDirs(sd).name, '^([A-Z]{2,3})_RefYear_2023_', 'tokens', 'once');
    if isempty(tok)
        warning('Skip (cannot parse state) -> %s', stateDirs(sd).name); 
        continue;
    end
    statename = tok{1};

    % ---------- NEW: get state global max from raw EV trace in parent folder ----------
    % Expect file: {STATE}_RefYear_2023_STEP_CHANGE_POE10_EV.csv in root (parent of statePath)
    rawEVfile = fullfile(root, sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_EV.csv', statename));
    rawMaxMW = NaN;
    if isfile(rawEVfile)
        Traw = read_ev_table(rawEVfile);
        dataCols = 4:min(27, width(Traw));
        rawMaxMW = max(Traw{:, dataCols(1:24)}, [], 'all', 'omitnan');   % global max across all hours
        if isempty(rawMaxMW) || ~isfinite(rawMaxMW) || rawMaxMW <= 0
            warning('[%s] Raw EV file found but global max invalid: %s', statename, rawEVfile);
            rawMaxMW = NaN;
        else
            fprintf('[%s] Global max from raw EV trace = %.6g MW (%s)\n', statename, rawMaxMW, rawEVfile);
        end
    else
        warning('[%s] Raw EV file not found in parent folder: %s', statename, rawEVfile);
    end
    % --------------------------------------------------------------------

    % Scenario subfolders (e.g., "3p1_solar_soak_evening_v2g" or "3p4_workplace_day_evening_discharge")
    scenDirs = dir(fullfile(statePath, '3p*'));
    scenDirs = scenDirs([scenDirs.isdir]);
    if isempty(scenDirs)
        warning('No scenario folders under: %s', statePath);
        continue;
    end

    for k = 1:numel(scenDirs)
        scenName = scenDirs(k).name;                 % e.g., "3p4_workplace_day_evening_discharge"
        scenPath = fullfile(scenDirs(k).folder, scenName);

        % File prefix that all your files use:
        basePrefix = sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_%s_', ...
                             statename, scenName);

        mobilityFile = fullfile(scenPath, [basePrefix 'mobility_full.csv']);
        if ~isfile(mobilityFile)
            warning('[%s|%s] Missing mobility file -> %s', statename, scenName, mobilityFile);
            continue;
        end

        % Read mobility once
        Tmob = read_ev_table(mobilityFile);

        fprintf('[%s | %s] Mobility OK. Building composites...\n', statename, scenName);

        for sc = scales
            vflexFile = fullfile(scenPath, sprintf('%sVflex_scaled_%d.csv', basePrefix, sc));
            if ~isfile(vflexFile)
                warning('  Missing Vflex file: %s (skip %d)', vflexFile, sc);
                continue;
            end

            Tvf = read_ev_table(vflexFile);

            % shape check
            if ~isequal(size(Tmob), size(Tvf))
                warning('  Size mismatch (mobility vs Vflex_%d) in %s', sc, scenPath);
                continue;
            end

            dataCols = 4:width(Tmob);  % Year,Month,Day then 24 hours
            Tcomp = Tmob;
            Tcomp{:, dataCols} = Tmob{:, dataCols} + Tvf{:, dataCols};

            % Save composite CSV (normalised)
            compCsv = fullfile(scenPath, sprintf('%sVflex_scaled_%d_composite.csv', basePrefix, sc));
            writetable(Tcomp, compCsv);
            fprintf('  -> %s\n', compCsv);

            % === RE-LOAD the saved composite CSV to plot ACTUAL normalised values ===
            Tcomp_disk = read_ev_table(compCsv);

            % First-week snapshot (normalised) with fixed y-limits [-0.01, 0.01]
            wMob = firstweek_vector(Tmob);
            wVf  = firstweek_vector(Tvf);
            wCmp = firstweek_vector(Tcomp_disk);

            fig = figure('Visible','off');
            plot(wMob, 'LineWidth', 1.2); hold on;
            plot(wVf,  'LineWidth', 1.2);
            plot(wCmp, 'LineWidth', 1.8);
            grid on; box on;
            xlabel('Hour of first week (1–168)');
            ylabel('EV fleet power (normalised, +charge / –discharge)');
            ylim([-0.01 0.01]); yticks(-0.01:0.005:0.01);
            title(sprintf('%s | %s | Vflex %d%% (normalised)', ...
                  statename, strrep(scenName,'_','\_'), sc));
            legend({'Mobility','Vflex (scaled)','Composite (CSV)'}, 'Location','best');

            pngOut = fullfile(scenPath, sprintf('%sVflex_scaled_%d_composite_firstweek.png', basePrefix, sc));
            exportgraphics(fig, pngOut, 'Resolution', 150);
            close(fig);
            fprintf('  -> %s\n', pngOut);

            % ---------- NEW: Denormalise the composite to MW using state's rawMaxMW ----------
            if ~isnan(rawMaxMW) && rawMaxMW > 0
                Tcomp_MW = Tcomp_disk;
                Tcomp_MW{:, dataCols} = Tcomp_disk{:, dataCols} * rawMaxMW;

                compCsvMW = fullfile(scenPath, sprintf('%sVflex_scaled_%d_composite_MW.csv', basePrefix, sc));
                writetable(Tcomp_MW, compCsvMW);
                fprintf('  -> %s\n', compCsvMW);

                % Plot first-week composite in MW (single line)
                wCmpMW = firstweek_vector(Tcomp_MW);

                fig2 = figure('Visible','off');
                plot(wCmpMW, 'LineWidth', 1.8); grid on; box on;
                xlabel('Hour of first week (1–168)');
                ylabel('Power (MW)');
                title(sprintf('%s | %s | Vflex %d%% (composite in MW)', ...
                      statename, strrep(scenName,'_','\_'), sc));
                pngOutMW = fullfile(scenPath, sprintf('%sVflex_scaled_%d_composite_MW_firstweek.png', basePrefix, sc));
                exportgraphics(fig2, pngOutMW, 'Resolution', 150);
                close(fig2);
                fprintf('  -> %s\n', pngOutMW);
            else
                warning('  [%s] Skipping MW export: rawMaxMW unavailable/invalid.', statename);
            end
            % -------------------------------------------------------------------------------
        end
    end
end
fprintf('\nAll done.\n');

%%
            % -------- Year-specific first-week subplot (2025, 2030, 2050) --------
            % Prefer MW composite if available, else normalised:
            usingMW = exist('Tcomp_MW','var') && ~isempty(Tcomp_MW) && all(isfinite(Tcomp_MW{1,4:27}));
            if usingMW
                TforYears = Tcomp_MW;
                yLabelStr = 'Power (MW)';
                yIsNormalised = false;
                outTag = 'MW';
            else
                TforYears = Tcomp_disk; % normalised
                yLabelStr = 'EV fleet power (normalised)';
                yIsNormalised = true;
                outTag = 'normalised';
            end

            yearsToPlot = [2025, 2030, 2050];
            weekVecs = cell(1, numel(yearsToPlot));
            yearLabels = strings(1, numel(yearsToPlot));

            for yi = 1:numel(yearsToPlot)
                [wYear, usedYear] = firstweek_vector_by_year(TforYears, yearsToPlot(yi));
                weekVecs{yi} = wYear;
                yearLabels(yi) = sprintf('%d', usedYear); % actual year used (in case target missing)
            end

            figY = figure('Visible','off');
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

            pngOutYears = fullfile(scenPath, ...
                sprintf('%sVflex_scaled_%d_composite_%s_firstweek_2025_2030_2050.png', basePrefix, sc, outTag));
            exportgraphics(figY, pngOutYears, 'Resolution', 150);
            close(figY);
            fprintf('  -> %s\n', pngOutYears);
            % -----------------------------------------------------------------------


%---------- Helpers ----------
function T = read_ev_table(fp)
% Read EV CSV (Year,Month,Day + 24 hours) and trim bogus leading rows:
% - rows with NaN/0/non-integer YEAR/MONTH/DAY
% - rows where any hour value has |value| > 1 (e.g., weekly scaling factors in normalised files)
    T = readtable(fp);

    if width(T) < 27
        error('Expected Year,Month,Day + 24 hourly cols (>=27 cols): %s', fp);
    end
    T.Properties.VariableNames(1:3) = {'YEAR','MONTH','DAY'};

    dataCols = 4:min(27, width(T));

    % Trim leading junk rows for normalised-style files
    while height(T) >= 1
        y = T{1,1}; m = T{1,2}; d = T{1,3};
        badDate = any(isnan([y m d])) || any([y m d] <= 0) ...
               || any(abs([y m d] - round([y m d])) > 1e-9);
        if ~badDate
            vmax = max(abs(T{1, dataCols(1:24)}));
            % If this is a raw EV file (MW), vmax may be >> 1. That's OK.
            % We only trim if vmax <= 1 should hold (normalised) but it's clearly junk (>1).
            if vmax <= 1
                break;   % looks like a normalised hourly row, keep
            end
            % If fp looks like a raw EV file (ends with '_EV.csv'), don't trim on vmax
            if contains(fp, '_RefYear_2023_STEP_CHANGE_POE10_EV.csv')
                break;
            end
        end
        T(1,:) = [];
        fprintf('  [trim] Dropped leading junk row in: %s\n', fp);
    end
end

function w = firstweek_vector(T)
% Flatten first 7 days × 24 hours (cols 4..27) into 168×1 vector.
    dataCols = 4:min(27, width(T));   % expect 24 hourly columns
    if height(T) < 7 || numel(dataCols) < 24
        error('Need at least 7 days × 24 hourly values.');
    end
    block = T{1:7, dataCols(1:24)};   % 7x24
    w = reshape(block.', [], 1);      % 168×1
end

function [w, usedYear] = firstweek_vector_by_year(T, targetYear)
% Return 168x1 vector for the first 7 days of targetYear (or nearest available year).
% Table T: YEAR, MONTH, DAY, then 24 hourly columns (1..24) starting at col 4.

    % Columns holding the 24 hourly values
    dataCols = 4:min(27, width(T));

    % Pull the YEAR column (assumed col 1 after standardisation)
    years = T{:,1};

    % Choose the target year or nearest available year
    if any(years == targetYear)
        usedYear = targetYear;
    else
        uniqYears = unique(years(~isnan(years)));
        if isempty(uniqYears)
            error('No valid YEAR values found in table.');
        end
        [~, idx] = min(abs(uniqYears - targetYear));
        usedYear = uniqYears(idx);
    end

    % Indices of rows for the chosen year
    idxYear = find(years == usedYear);
    if numel(idxYear) < 7
        error('Year %d has fewer than 7 rows (days) in this file.', usedYear);
    end

    % Take the first 7 days of that year and reshape 7x24 -> 168x1
    block = T{idxYear(1:7), dataCols(1:24)};   % 7x24
    w = reshape(block.', [], 1);               % 168x1
end

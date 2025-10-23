function plot_state_weekly_comparisons()
% Compare a first week of:
%   (a) withoutEV baseline vs final controlled demand (per scenario)
%   (b) withoutEV baseline vs final partial-V2G demand (per scenario, per scale)
%
% Run from: "Demand Traces Hourly Resolution Normalised copy"

clc;
root   = pwd;
scales = [50 75 100];

% Discover states from the partial_v2g folder names
stateDirs = dir(fullfile(root, '*_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_partial_v2g'));
stateDirs = stateDirs([stateDirs.isdir]);
assert(~isempty(stateDirs), 'No "*_EV_normalised_partial_v2g" folders found under: %s', root);

for sd = 1:numel(stateDirs)
    v2gStatePath = fullfile(stateDirs(sd).folder, stateDirs(sd).name);

    % Parse state token
    tok = regexp(stateDirs(sd).name, '^([A-Z]{2,3})_RefYear_2023_', 'tokens', 'once');
    if isempty(tok), warning('Skip (cannot parse state): %s', stateDirs(sd).name); continue; end
    state = tok{1};

    % Baseline file (withoutEV) in main folder
    baseFile = fullfile(root, sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_withoutEV.csv', state));
    if ~isfile(baseFile)
        warning('[%s] Missing withoutEV baseline: %s', state, baseFile);
        continue;
    end
    Tbase = read_table_keepMW(baseFile);

    % Scenario list from the V2G state folder
    scenDirs = dir(fullfile(v2gStatePath, '3p*'));
    scenDirs = scenDirs([scenDirs.isdir]);
    if isempty(scenDirs)
        warning('[%s] No scenarios found in: %s', state, v2gStatePath);
        continue;
    end

    % ---------------- A) Coordinated charging figure (all scenarios) ----------------
    % Collect first-week vectors for each scenario
    wBase_all = {}; wCtrl_all = {}; scenLabels = {};
    for k = 1:numel(scenDirs)
        scenName = scenDirs(k).name;  % e.g., 3p1_solar_soak_evening_v2g
        ctrlCsv  = fullfile(root, sprintf('%s_%s_controlled_demand_MW_final.csv', state, scenName));
        if ~isfile(ctrlCsv)
            fprintf('  [skip coordinated] %s not found\n', ctrlCsv);
            continue;
        end
        Tctrl = read_table_keepMW(ctrlCsv);
        [Tb, Tc] = align_by_date(Tbase, Tctrl);
        if height(Tb) < 7 || height(Tc) < 7
            fprintf('  [skip coordinated] insufficient overlap: %s\n', scenName);
            continue;
        end
        wBase = firstweek_vector(Tb);  % 168x1
        wCtrl = firstweek_vector(Tc);
        wBase_all{end+1} = wBase; %#ok<*AGROW>
        wCtrl_all{end+1} = wCtrl;
        scenLabels{end+1} = scenName;
    end

    if ~isempty(scenLabels)
        % Decide tile layout (nice grid)
        n = numel(scenLabels);
        ncols = min(3, n);
        nrows = ceil(n / ncols);

        % Common y-lims across subplots
        allVals = [cat(1, wBase_all{:}); cat(1, wCtrl_all{:})];
        ymax = max(allVals, [], 'all', 'omitnan');
        ymin = min(allVals, [], 'all', 'omitnan');
        pad  = 0.02 * max(1, ymax - ymin);
        yl   = [ymin - pad, ymax + pad];

        figA = figure('Visible','off','Position',[100 60 1400 900]);
        tlA  = tiledlayout(nrows, ncols, 'TileSpacing','compact', 'Padding','compact');
        for i = 1:n
            nexttile;
            plot(wBase_all{i}, 'LineWidth', 1.0); hold on;
            plot(wCtrl_all{i}, 'LineWidth', 1.4);
            grid on; box on; ylim(yl);
            xlabel('Hour of week (1–168)'); ylabel('Power (MW)');
            title(strrep(scenLabels{i}, '_', '\_'));
            if i == 1
                legend({'withoutEV','Controlled final'}, 'Location','best');
            end
        end
        sgtitle(tlA, sprintf('%s — Coordinated charging vs withoutEV (first week)', state));
        outA = fullfile(v2gStatePath, sprintf('%s_coordinated_vs_withoutEV_firstweek.png', state));
        exportgraphics(figA, outA, 'Resolution', 150); close(figA);
        fprintf('Saved: %s\n', outA);
    else
        fprintf('[%s] No coordinated plots produced (no matching final files).\n', state);
    end

    % ---------------- B) Partial V2G figures (one per scale) ----------------
    for sc = scales
        wBase_all = {}; wV2G_all = {}; scenLabels = {};
        for k = 1:numel(scenDirs)
            scenName = scenDirs(k).name;
            v2gCsv   = fullfile(root, sprintf('%s_%s_Vflex_scaled_%d_demand_MW_final.csv', state, scenName, sc));
            if ~isfile(v2gCsv)
                fprintf('  [skip V2G %d%%] %s not found\n', sc, v2gCsv);
                continue;
            end
            Tv2g = read_table_keepMW(v2gCsv);
            [Tb, Tv] = align_by_date(Tbase, Tv2g);
            if height(Tb) < 7 || height(Tv) < 7
                fprintf('  [skip V2G %d%%] insufficient overlap: %s\n', sc, scenName);
                continue;
            end
            wBase = firstweek_vector(Tb);
            wV2G  = firstweek_vector(Tv);
            wBase_all{end+1} = wBase;
            wV2G_all{end+1}  = wV2G;
            scenLabels{end+1} = scenName;
        end

        if isempty(scenLabels)
            fprintf('[%s] No V2G plots produced for Vflex %d%%.\n', state, sc);
            continue;
        end

        n = numel(scenLabels);
        ncols = min(3, n);
        nrows = ceil(n / ncols);

        allVals = [cat(1, wBase_all{:}); cat(1, wV2G_all{:})];
        ymax = max(allVals, [], 'all', 'omitnan');
        ymin = min(allVals, [], 'all', 'omitnan');
        pad  = 0.02 * max(1, ymax - ymin);
        yl   = [ymin - pad, ymax + pad];

        figB = figure('Visible','off','Position',[100 60 1400 900]);
        tlB  = tiledlayout(nrows, ncols, 'TileSpacing','compact', 'Padding','compact');
        for i = 1:n
            nexttile;
            plot(wBase_all{i}, 'LineWidth', 1.0); hold on;
            plot(wV2G_all{i},  'LineWidth', 1.4);
            grid on; box on; ylim(yl);
            xlabel('Hour of week (1–168)'); ylabel('Power (MW)');
            title(strrep(scenLabels{i}, '_', '\_'));
            if i == 1
                legend({'withoutEV','Partial V2G final'}, 'Location','best');
            end
        end
        sgtitle(tlB, sprintf('%s — Partial V2G (Vflex %d%%) vs withoutEV (first week)', state, sc));
        outB = fullfile(v2gStatePath, sprintf('%s_partialV2G_Vflex_%d_vs_withoutEV_firstweek.png', state, sc));
        exportgraphics(figB, outB, 'Resolution', 150); close(figB);
        fprintf('Saved: %s\n', outB);
    end
end

fprintf('\nAll done.\n');
end  % ==== main ====


% ======================= Helpers =======================

function T = read_table_keepMW(fp)
% Read MW table: YEAR,MONTH,DAY + 24 hourly cols; trim junk leading rows.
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
% Inner-join by YEAR,MONTH,DAY; keep overlapping days, equalise hour columns.
    h1 = 4:min(27, width(Ta));
    h2 = 4:min(27, width(Tb));
    hN = min(length(h1), length(h2));
    [~, ia, ib] = intersect(Ta{:,1:3}, Tb{:,1:3}, 'rows');
    T1 = Ta(ia, [1:3, 4:(3+hN)]);
    T2 = Tb(ib, [1:3, 4:(3+hN)]);
    T1.Properties.VariableNames(1:3) = {'YEAR','MONTH','DAY'};
    T2.Properties.VariableNames(1:3) = {'YEAR','MONTH','DAY'};
end

function w = firstweek_vector(T)
% Return first 7*24 hours flattened to 168x1.
    dataCols = 4:min(27, width(T));
    if height(T) < 7, error('Need at least 7 days.'); end
    block = T{1:7, dataCols(1:24)};
    w = reshape(block.', [], 1);
end

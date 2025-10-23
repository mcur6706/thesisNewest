%% plot_first_week_charging_only_by_state_vertical.m
% Vertically stacked subplots (one column).
% - Scans each "*_EV_normalised_reshapedCharging" state folder
% - Baseline: {STATE}_RefYear_2023_STEP_CHANGE_POE10_allEV*.csv
% - Scenarios: *_2p*_charging_only_MW_final.csv  (skip 2p3)
% - Years: 2025, 2040, 2050
% - First week of July (year-specific)
% - Saves one PNG per year to "<state>/plots/"

clc; clear; close all;

%% --- USER SETTINGS ---
yearsToPlot      = [2025 2040 2050];
stateFolderGlob  = '*_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_reshapedCharging';
scenarioPattern  = '*_2p*_charging_only_MW_final.csv';  % we'll skip 2p3 below
lineW            = 1.5;

%% --- FIND STATE FOLDERS ---
stateDirs = dir(stateFolderGlob);
if isempty(stateDirs)
    error('No state folders matching "%s" under %s', stateFolderGlob, pwd);
end

for s = 1:numel(stateDirs)
    if ~stateDirs(s).isdir, continue; end
    statePath = fullfile(stateDirs(s).folder, stateDirs(s).name);
    [~, stateFolderName] = fileparts(statePath);
    STATE = extractBefore(stateFolderName, '_RefYear'); % e.g., "NSW"

    fprintf('\n========== STATE: %s ==========\n', STATE);

    % Baseline allEV (look in state folder, else parent folder)
    baseCand1 = dir(fullfile(statePath, sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_allEV*.csv', STATE)));
    baseCand2 = dir(fullfile(stateDirs(s).folder, sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_allEV*.csv', STATE)));
    baseList  = baseCand1; if isempty(baseList), baseList = baseCand2; end
    if isempty(baseList)
        warning('  Baseline allEV not found for %s. Skipping state.', STATE);
        continue;
    end
    baseFile = fullfile(baseList(1).folder, baseList(1).name);

    % Scenario files (charging-only) inside reshaped folder
    scenFiles = dir(fullfile(statePath, scenarioPattern));
    if isempty(scenFiles)
        warning('  No scenario charging-only CSVs in %s', statePath);
        continue;
    end

    % Keep all except 2p3 (duplicate of 2p1)
    keep = false(size(scenFiles));
    for i = 1:numel(scenFiles)
        keep(i) = ~contains(scenFiles(i).name, '_2p3_');
    end
    scenFiles = scenFiles(keep);
    if isempty(scenFiles)
        warning('  Only 2p3 found (skipped). Nothing to plot for %s.', STATE);
        continue;
    end

    % Load baseline once (hourly timetable)
    Tbase  = read_daily_csv_strict(baseFile);
    TTbase = to_hourly_tt(Tbase, 'MW');  % uncontrolled baseline

    % Parse labels (strip "2pX_" and tidy underscores)
    scenInfo = struct('path',{},'label',{});
    for i = 1:numel(scenFiles)
        fp = fullfile(scenFiles(i).folder, scenFiles(i).name);
        nm = scenFiles(i).name;
        parts = split(nm, '_');
        idx = find(startsWith(parts, '2p'), 1, 'first');
        if isempty(idx)
            label = erase(nm, '.csv');
        else
            upto = find(startsWith(parts, 'charging'), 1, 'first');
            if isempty(upto), upto = numel(parts); end
            scenarioChunk = strjoin(parts(idx:upto-1), '_'); % like "2p1_solar_soak"
            label = regexprep(scenarioChunk, '^2p\d+_', ''); % drop "2pX_"
            label = strrep(label, '_', ' ');
        end
        scenInfo(end+1).path = fp; %#ok<AGROW>
        scenInfo(end).label  = label;
    end

    % Plot output folder
    plotDir = fullfile(statePath, 'plots');
    if ~exist(plotDir, 'dir'), mkdir(plotDir); end

    % --- Loop years ---
    for yy = yearsToPlot
        [tB, yB] = timetable_to_arrays(TTbase);
        idxW = first_week_of_month_idx(tB, yy, 7);
        if ~any(idxW)
            fprintf('  %s: no July %d data in baseline. Skipping year.\n', STATE, yy);
            continue;
        end

        % Collect scenario weekly data & compute common y-lims
        nScen   = numel(scenInfo);
        weekly  = cell(nScen,1);
        yMin    = +Inf; 
        yMax    = -Inf;

        for i = 1:nScen
            Ti  = read_daily_csv_strict(scenInfo(i).path);
            TTi = to_hourly_tt(Ti, 'MWs');

            % Align to baseline axis
            [TTBa, TTiA] = align_intersection(TTbase, TTi);
            [tA, yBA]    = timetable_to_arrays(TTBa);
            [~,  ySi]    = timetable_to_arrays(TTiA);

            % Pick first week of July (aligned axis)
            idxA = first_week_of_month_idx(tA, yy, 7);
            weekly{i} = struct('t', tA(idxA), 'yB', yBA(idxA), 'yS', ySi(idxA), ...
                               'label', scenInfo(i).label);

            if any(idxA)
                yMin = min([yMin; yBA(idxA); ySi(idxA)]);
                yMax = max([yMax; yBA(idxA); ySi(idxA)]);
            end
        end

        if ~isfinite(yMin) || ~isfinite(yMax)
            fprintf('  %s: no first-week July data across scenarios for %d.\n', STATE, yy);
            continue;
        end
        pad = 0.05*(yMax - yMin + eps);
        yL  = [yMin - pad, yMax + pad];

        % --------- Vertical stacked subplots ---------
        fig = figure('Color','w','Visible','off');
        tl  = tiledlayout(nScen, 1, 'Padding','compact', 'TileSpacing','compact');
        title(tl, sprintf('%s – Charging-only scenarios vs baseline | First week of July %d', STATE, yy), ...
              'FontWeight','bold');

        for i = 1:nScen
            nexttile;
            W = weekly{i};
            if isempty(W) || isempty(W.t)
                text(0.5,0.5,'No data','HorizontalAlignment','center'); axis off;
                continue;
            end
            plot(W.t, W.yB, '--', 'LineWidth', lineW); hold on;
            plot(W.t, W.yS,  '-', 'LineWidth', lineW);
            grid on; box on; ylim(yL);
            ylabel('MW');
            title(W.label, 'Interpreter','none');
            if i == nScen
                xlabel('Time');
            else
                set(gca,'XTickLabel',[]); % declutter middle panels
            end
            legend('Baseline (allEV)','Scenario','Location','best'); legend boxoff;
        end

        outPng = fullfile(plotDir, sprintf('%s_charging_only_JulyWeek_%d_vertical.png', STATE, yy));
        exportgraphics(fig, outPng, 'Resolution', 150);
        close(fig);
        fprintf('  -> saved %s\n', outPng);
    end
end

fprintf('\nAll states done (vertical stack).\n');

%% ===================== Helpers =====================

function T = read_daily_csv_strict(path)
    % Daily-wide CSV: Year,Month,Day,1..24
    opts = detectImportOptions(path, 'NumHeaderLines', 0);
    T = readtable(path, opts);
    % Drop a junk second row if present
    if height(T) >= 2 && any(contains(string(T{2,:}), "Var"))
        T(2,:) = [];
    end
    if width(T) < 27
        error('File %s must have >= 27 columns (Year,Month,Day,1..24).', path);
    end
    T.Properties.VariableNames(1:27) = [{'Year','Month','Day'}, arrayfun(@num2str, 1:24, 'UniformOutput', false)];
    % Ensure numeric hours
    for k = 4:27
        if ~isnumeric(T{:,k}), T{:,k} = str2double(string(T{:,k})); end
    end
end

function TT = to_hourly_tt(T, colname)
    Y=T.Year; M=T.Month; D=T.Day; nDays=height(T);
    t = NaT(nDays*24,1); y = zeros(nDays*24,1); p=1;
    for i=1:nDays
        base = datetime(Y(i),M(i),D(i),0,0,0);
        h    = (0:23)'; 
        ti   = base + hours(h); 
        vi   = T{i,4:27}.';
        t(p:p+23)=ti; y(p:p+23)=vi; p=p+24;
    end
    TT = timetable(t,y,'VariableNames',{colname}); TT = sortrows(TT);
    bad = isnat(TT.t) | isnan(TT.(colname));
    if any(bad), TT(bad,:) = []; end
    TT.Properties.DimensionNames = {'Time','Vars'};
end

function [t, y] = timetable_to_arrays(TT)
    t = TT.Time; y = TT{:,1};
end

function [TTa, TTb] = align_intersection(TTa, TTb)
    t_common = intersect(TTa.Time, TTb.Time);
    TTa = sortrows(TTa(ismember(TTa.Time, t_common), :));
    TTb = sortrows(TTb(ismember(TTb.Time, t_common), :));
end

function idx = first_week_of_month_idx(t, yearWanted, monthWanted)
    idxM = (year(t) == yearWanted) & (month(t) == monthWanted);
    if ~any(idxM), idx = idxM; return; end
    dlist = unique(day(t(idxM)));
    if isempty(dlist), idx = false(size(t)); return; end
    takeDays = dlist(1:min(7, numel(dlist)));
    idx = (year(t) == yearWanted) & (month(t) == monthWanted) & ismember(day(t), takeDays);
end

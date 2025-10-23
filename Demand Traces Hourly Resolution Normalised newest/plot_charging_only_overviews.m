%% plot_charging_only_overviews.m
% Build overview plots (baseline + all scenarios) for each state.
% One figure per target year (first week of July), saved into each scenario/plots folder.

clc; clear; close all;

% ---------- SETTINGS ----------
state_glob    = '*_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_reshapedCharging';
years_to_plot = [2024 2040 2050];
target_month  = 7;   % July
lineWidth     = 1.8;

% ---------- FIND STATE FOLDERS ----------
stateDirs = dir(state_glob);
if isempty(stateDirs)
    error('No state folders matching "%s" in %s', state_glob, pwd);
end

for s = 1:numel(stateDirs)
    if ~stateDirs(s).isdir, continue; end
    statePath = fullfile(stateDirs(s).folder, stateDirs(s).name);
    [~, stateFolderName] = fileparts(statePath);
    STATE = extractBefore(stateFolderName, '_RefYear'); % best-effort
    fprintf('\n========== STATE: %s ==========\n', STATE);

    % --- Baseline uncontrolled file
    allEV = dir(fullfile(statePath, sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_allEV*.csv', STATE)));
    if isempty(allEV)
        warning('No uncontrolled %s_RefYear_2023_STEP_CHANGE_POE10_allEV*.csv in %s (skip).', STATE, statePath);
        continue;
    end
    Tall = read_daily_csv_strict(fullfile(allEV(1).folder, allEV(1).name));
    [t_base, P_base] = daily_to_hourly(Tall);

    % --- Find scenario outputs (charging-only final MW) in the STATE FOLDER
    scenOut = dir(fullfile(statePath, sprintf('%s_*_charging_only_MW_final.csv', STATE)));
    if isempty(scenOut)
        warning('No scenario charging-only outputs found in %s (files "*_charging_only_MW_final.csv").', statePath);
        continue;
    end

    % --- Load all scenarios and build a common time axis across baseline + all scenarios
    % Store temporary per-scenario time series first
    tmpScen = struct('name', {}, 't', {}, 'y', {});
    for k = 1:numel(scenOut)
        f = fullfile(scenOut(k).folder, scenOut(k).name);
        [~, stem, ~] = fileparts(f);
        % Expect <STATE>_<SCEN>_charging_only_MW_final
        tok = regexp(stem, sprintf('^%s_(.+)_charging_only_MW_final$', STATE), 'tokens', 'once');
        if isempty(tok), continue; end
        scenName = string(tok{1});

        T = read_daily_csv_strict(f);
        [t_s, y_s] = daily_to_hourly(T);

        tmpScen(end+1).name = scenName; %#ok<AGROW>
        tmpScen(end).t = t_s;
        tmpScen(end).y = y_s;
    end

    if isempty(tmpScen)
        warning('No valid scenario outputs parsed for %s.', STATE);
        continue;
    end

    % Build intersection time axis across ALL series (baseline + every scenario)
    t_common = t_base;
    for k = 1:numel(tmpScen)
        t_common = intersect(t_common, tmpScen(k).t);
    end
    if isempty(t_common)
        warning('No common timestamps across baseline and scenarios for %s. Skipping.', STATE);
        continue;
    end

    % Slice baseline & scenarios to the common axis
    [~, ia] = ismember(t_common, t_base);
    P_base_common = P_base(ia);

    scenarioNames = strings(0);
    scenY = {};
    for k = 1:numel(tmpScen)
        [~, ib] = ismember(t_common, tmpScen(k).t);
        scenarioNames(end+1) = tmpScen(k).name; %#ok<AGROW>
        scenY{end+1} = tmpScen(k).y(ib);        %#ok<AGROW>
    end

    % --- Find scenario subfolders to drop the plots into (2p*/3p* typical)
    scenDirs = [dir(fullfile(statePath, '2p*')); dir(fullfile(statePath, '3p*'))];
    if isempty(scenDirs)
        % If no subfolders, fallback to saving plots under <state>/plots/
        scenDirs = dir(statePath); scenDirs = scenDirs([scenDirs.isdir]);
        scenDirs = scenDirs(1);  % dummy entry
        scenDirs(1).name = '';   % indicates root
    end

    % ---------- Make and save figures for each target year ----------
    for yy = years_to_plot
        % first 7 calendar days of July on common axis
        idxJul = (year(t_common)==yy) & (month(t_common)==target_month);
        if ~any(idxJul)
            fprintf('  [info] No July %d data for %s; skipping that year.\n', yy, STATE);
            continue;
        end
        days_jul = unique(day(t_common(idxJul)));
        if isempty(days_jul)
            fprintf('  [info] July %d selection empty for %s; skipping.\n', yy, STATE);
            continue;
        end
        first7 = days_jul(1:min(7, numel(days_jul)));
        idxW = (year(t_common)==yy) & (month(t_common)==target_month) & ismember(day(t_common), first7);

        t_plot    = t_common(idxW);
        base_plot = P_base_common(idxW);

        % Figure layout
        nScen = numel(scenarioNames);
        nRows = nScen + 1; nCols = 1;

        fig = figure('Color','w','Visible','off','Name',sprintf('%s July week %d overview', STATE, yy));
        fig.Position(3:4) = [1200, 900];

        ax = gobjects(nRows,1);

        % --- Top: baseline ---
        ax(1) = subplot(nRows, nCols, 1);
        plot(t_plot, base_plot, 'LineWidth', lineWidth);
        grid on; box on;
        title(sprintf('%s baseline (OSPO) — first week of July %d', STATE, yy), 'Interpreter','none');
        ylabel('MW');
        auto_ylim(ax(1), base_plot);

        % --- Scenarios ---
        for i = 1:nScen
            ax(i+1) = subplot(nRows, nCols, i+1);
            y_plot = scenY{i}(idxW);
            plot(t_plot, y_plot, 'LineWidth', lineWidth);
            grid on; box on;
            title(sprintf('%s', scenarioNames(i)), 'Interpreter','none');
            ylabel('MW');
            if i == nScen, xlabel('Time'); end
            auto_ylim(ax(i+1), y_plot);
        end

        linkaxes(ax, 'x');

        % Save the SAME figure into each scenario/plots folder
        for d = 1:numel(scenDirs)
            if isempty(scenDirs(d).name)
                saveDir = fullfile(statePath, 'plots');
            else
                saveDir = fullfile(scenDirs(d).folder, scenDirs(d).name, 'plots');
            end
            if ~exist(saveDir, 'dir'), mkdir(saveDir); end

            pngName = sprintf('%s_overview_firstWeek_July_%d.png', STATE, yy);
            saveas(fig, fullfile(saveDir, pngName));
        end

        close(fig);
        fprintf('  Saved July %d overview plots into each scenario/plots folder for %s.\n', yy, STATE);
    end
end

fprintf('\nAll plotting done.\n');

% ---------- LOCAL HELPERS ----------

function T = read_daily_csv_strict(path)
    % Expected first 27 columns: Year, Month, Day, 1..24
    opts = detectImportOptions(path, 'NumHeaderLines', 0);
    T = readtable(path, opts);
    if height(T) >= 2 && any(contains(string(T{2,:}), "Var"))
        T(2,:) = [];
    end
    if width(T) < 27
        error('File %s must have at least 27 columns (Year,Month,Day,1..24).', path);
    end
    T.Properties.VariableNames(1:27) = [{'Year','Month','Day'}, arrayfun(@num2str, 1:24, 'UniformOutput', false)];
    for k = 4:27
        if ~isnumeric(T{:,k})
            T{:,k} = str2double(string(T{:,k}));
        end
    end
end

function [t, y] = daily_to_hourly(T)
    Y=T.Year; M=T.Month; D=T.Day;
    nDays=height(T); t=NaT(nDays*24,1); y=zeros(nDays*24,1);
    p=1;
    for i=1:nDays
        base=datetime(Y(i),M(i),D(i),0,0,0);
        h=(0:23)'; ti=base+hours(h); vi=T{i,4:27}.';
        t(p:p+23)=ti; y(p:p+23)=vi; p=p+24;
    end
    bad=isnat(t)|isnan(y); t(bad)=[]; y(bad)=[]; % drop any NaNs
end

function [tC, A1, A2] = align_intersection(t1, y1, t2, y2)
    tC = intersect(t1, t2);
    [~, ia] = ismember(tC, t1);
    [~, ib] = ismember(tC, t2);
    A1 = y1(ia); A2 = y2(ib);
end

function auto_ylim(ax, y)
    set(ax, 'YLim', compute_limits(y, 0.08)); % 8% padding
end

function L = compute_limits(y, frac)
% Return [ymin, ymax] padded by 'frac' of the data span; handles NaNs & flat lines.
y = y(~isnan(y));
if isempty(y)
    L = [0 1];
    return;
end
ymin = min(y); ymax = max(y);
span = ymax - ymin;
if span <= 0
    pad = max(1, max(abs([ymin ymax])) * 0.05);
    L = [ymin - pad, ymax + pad];
else
    pad = span * frac;
    L = [ymin - pad, ymax + pad];
end
end

%% plot_ev_components_firstweek.m
% For each {STATE}_3p6_near_optimal_flattening_controlled_demand_MW_final_{AVAIL}_TILED_LP.csv,
% create ONE figure with THREE subplots (years 2024, 2040, 2050), showing EV component only:
%   - Uncontrolled EV (allEV)
%   - Original 3p6 composite
%   - LP-tiled composite

clc; clear; close all;

% -------- user knobs --------
YearsToPlot = [2024 2040 2050];   % which years to show as subplots
TargetMonth = 7;                  % 7 = July
LineW_u  = 1.4;                   % uncontrolled line width
LineW_o  = 1.6;                   % original 3p6 line width
LineW_lp = 1.8;                   % TILED-LP line width
FigureVisible = 'off';            % 'on' for interactive, 'off' for batch/headless
DPI = 150;                        % export resolution
% ----------------------------

% Find all TILED_LP composites; these determine (STATE, AVAIL) pairs to plot
tilList = dir('*_3p6_near_optimal_flattening_controlled_demand_MW_final_*_TILED_LP.csv');
if isempty(tilList)
    error('No "*_final_*_TILED_LP.csv" found in %s', pwd);
end

for k = 1:numel(tilList)
    f_tiled = tilList(k).name;

    % Parse STATE and AVAIL from filename:
    % STATE_3p6_near_optimal_flattening_controlled_demand_MW_final_{AVAIL}_TILED_LP.csv
    tokens = regexp(f_tiled, '^(.*?)_3p6_near_optimal_flattening_controlled_demand_MW_final_(\d+)_TILED_LP\.csv$', 'tokens', 'once');
    if isempty(tokens)
        fprintf('Skipping unrecognized filename: %s\n', f_tiled);
        continue;
    end
    STATE = tokens{1};
    AVAIL = tokens{2};

    % Companion files
    f_allEV = sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_allEV.csv', STATE);
    f_orig  = sprintf('%s_3p6_near_optimal_flattening_controlled_demand_MW_final_%s.csv', STATE, AVAIL);

    if ~exist(f_allEV, 'file')
        fprintf('[%s avail=%s] Missing uncontrolled EV file: %s (skip)\n', STATE, AVAIL, f_allEV);
        continue;
    end
    if ~exist(f_orig, 'file')
        fprintf('[%s avail=%s] Missing original 3p6 file: %s (skip)\n', STATE, AVAIL, f_orig);
        continue;
    end

    % Read EV components (normalize headers; delete 2nd row for allEV)
    T_allEV  = read_dailywide_any(f_allEV, true,  true);
    T_orig   = read_dailywide_any(f_orig,  false, true);
    T_tiled  = read_dailywide_any(f_tiled, false, true);

    TT_allEV = dailyWide_to_hourlyTT(T_allEV, 'EVu');
    TT_orig  = dailyWide_to_hourlyTT(T_orig,  'EV3p6');
    TT_tiled = dailyWide_to_hourlyTT(T_tiled, 'EVlp');

    % Align on common hourly axis
    [TTa, TTb] = align_intersection(TT_allEV, TT_orig);
    [TTa, TTc] = align_intersection(TTa, TT_tiled);

    t    = TTa.Time;
    EVu  = TTa.EVu;     % uncontrolled EV
    EV3  = TTb.EV3p6;   % original 3p6
    EVlp = TTc.EVlp;    % TILED-LP

    % --- create figure FIRST, then attach tiledlayout to that figure ---
    nY  = numel(YearsToPlot);
    fig = figure('Color','w','Visible',FigureVisible);
    fig.Position(3) = 1100;
    fig.Position(4) = 300 + 220*nY;

    tlo = tiledlayout(fig, nY, 1, 'TileSpacing','compact', 'Padding','compact');
    title(tlo, sprintf('%s | EV Component Only | avail=%s', STATE, AVAIL), 'Interpreter','none');

    for yi = 1:nY
        yy = YearsToPlot(yi);

        idxW = pick_one_clean_week(t, yy, TargetMonth);
        if ~any(idxW)
            % fall back to first clean 168h anywhere in the year
            idxW = pick_first_clean_168h_in_year(t, yy);
        end

        ax = nexttile(tlo); hold(ax,'on');
        if any(idxW)
            pos = find(idxW);
            if numel(pos) > 168, pos = pos(1:168); end

            plot(ax, t(pos), EVu(pos),  '-', 'LineWidth', LineW_u);
            plot(ax, t(pos), EV3(pos),  '-', 'LineWidth', LineW_o);
            plot(ax, t(pos), EVlp(pos), '-', 'LineWidth', LineW_lp);
            grid(ax,'on'); box(ax,'on'); ylabel(ax,'MW');

            % Display exact calendar span in the title
            spanStr = sprintf('%s – %s', datestr(t(pos(1))), datestr(t(pos(end))));
            title(ax, sprintf('First clean 168h — July %d (%s)', yy, spanStr), 'Interpreter','none');
            if yi == nY, xlabel(ax,'Time'); end
            legend(ax, 'Uncontrolled EV','Original 3p6','LP-tiled', 'Location','best');
        else
            axis(ax,'off');
            text(0.5,0.5,sprintf('No clean 168h block found for %d', yy), ...
                 'HorizontalAlignment','center','Parent',ax);
        end
    end

    % Save using the FIGURE handle (not the layout), then close
    outPng = sprintf('%s_avail%s_EV_JulyFirstWeek_2024_2040_2050.png', STATE, AVAIL);
    drawnow;  % ensure rendering completed
    exportgraphics(fig, outPng, 'Resolution', DPI);
    fprintf('[%s avail=%s] Saved %s\n', STATE, AVAIL, outPng);
    close(fig);
end

fprintf('\nAll done.\n');

% ============================ HELPERS ============================

function T = read_dailywide_any(fname, deleteSecondRow, forceHeader27)
    % Robust daily-wide reader:
    % - optionally delete the 2nd row
    % - optionally force first 27 headers to Year,Month,Day,1..24
    % - numericise columns 4..27
    opts = detectImportOptions(fname, 'NumHeaderLines', 0);
    T = readtable(fname, opts);
    if deleteSecondRow && height(T) >= 2
        T(2,:) = [];
    end
    if forceHeader27
        ncols = width(T);
        if ncols < 27
            error('File %s has only %d columns; need at least 27 (Year,Month,Day,1..24).', fname, ncols);
        end
        newNames = [{'Year','Month','Day'}, arrayfun(@num2str, 1:24, 'UniformOutput', false)];
        T.Properties.VariableNames(1:27) = newNames;
    else
        must = {'Year','Month','Day'};
        if any(~ismember(must, T.Properties.VariableNames(1:min(27,width(T)))))
            newNames = [{'Year','Month','Day'}, arrayfun(@num2str, 1:24, 'UniformOutput', false)];
            T.Properties.VariableNames(1:27) = newNames;
        end
    end
    for k = 4:27
        if ~isnumeric(T{:,k}), T{:,k} = str2double(string(T{:,k})); end
    end
end

function TT = dailyWide_to_hourlyTT(T, varname)
    % Convert daily-wide table (Year,Month,Day,1..24) to hourly timetable.
    Y=T.Year; M=T.Month; D=T.Day; nDays=height(T);
    t  = NaT(nDays*24,1);
    y  = zeros(nDays*24,1);
    p=1;
    for i=1:nDays
        base = datetime(Y(i),M(i),D(i),0,0,0);
        hrs  = (0:23)';
        ti   = base + hours(hrs);
        vi   = T{i,4:27}.';
        t(p:p+23) = ti;  y(p:p+23) = vi;  p = p + 24;
    end
    TT = timetable(t, y, 'VariableNames', {varname});
    bad = isnat(TT.t) | isnan(TT.(varname));
    if any(bad), TT(bad,:) = []; end
    TT = sortrows(TT);
    TT.Properties.DimensionNames = {'Time','Vars'};
end

function [TTa, TTb] = align_intersection(TTa, TTb)
    % Align two timetables on the intersection of timestamps.
    t_common = intersect(TTa.Time, TTb.Time);
    TTa = sortrows(TTa(ismember(TTa.Time, t_common), :));
    TTb = sortrows(TTb(ismember(TTb.Time, t_common), :));
end

function idxWeek = pick_one_clean_week(t, yearVal, monthVal)
    % Return exactly 168 consecutive hourly samples for the first full 7-day window
    % inside the given month/year. Returns logical index over t.
    idxWeek = false(size(t));
    idxYM = (year(t)==yearVal) & (month(t)==monthVal);
    if ~any(idxYM), return; end
    tt = t(idxYM);
    basePos = find(idxYM);
    dlist = unique(day(tt), 'stable');
    for k = 1:numel(dlist)-6
        daysWin = dlist(k:k+6);
        localMask = ismember(day(tt), daysWin);
        pos = basePos(localMask);
        if numel(pos) >= 168
            pos = pos(1) + (0:167);
            if pos(end) <= numel(t) && all(hours(diff(t(pos)))==1)
                idxWeek(pos) = true; return;
            end
        end
    end
end

function idx168 = pick_first_clean_168h_in_year(t, yearVal)
    % Fallback: first strictly consecutive 168h block anywhere in the year
    idx168 = false(size(t));
    idxY = (year(t)==yearVal);
    posY = find(idxY);
    for start = 1:(numel(posY)-168)
        pos = posY(start) + (0:167);
        if pos(end) <= numel(t) && all(hours(diff(t(pos)))==1)
            idx168(pos) = true; return;
        end
    end
end

%% plot_vflex_firstweek_energy70.m
% Plot Vflex only (Original 3p6 vs LP-tiled) for first clean 168h of July
% in years 2024, 2040, 2050.
% Vmob is rebuilt from the normalised mobility file with the per-year
% 70% energy rule vs. uncontrolled EV (EVu).
%
% Expected files per STATE:
%   STATE_RefYear_2023_STEP_CHANGE_POE10_allEV.csv
%   STATE_3p6_near_optimal_flattening_controlled_demand_MW_final_{AVAIL}.csv
%   STATE_3p6_near_optimal_flattening_controlled_demand_MW_final_{AVAIL}_TILED_LP.csv
%   STATE_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_3p6_near_optimal_flattening_mobility_full.csv

clc; clear; close all;

% -------- user knobs --------
YearsToPlot   = [2024 2040 2050];
TargetMonth   = 7;            % July
FigureVisible = 'off';        % 'on' to view windows, 'off' for batch
DPI           = 150;          % PNG resolution
LW_fx_o       = 1.6;          % line widths
LW_fx_lp      = 1.8;
% ----------------------------

% Drive off LP outputs present in the folder
tilList = dir('*_3p6_near_optimal_flattening_controlled_demand_MW_final_*_TILED_LP.csv');
if isempty(tilList)
    error('No "*_final_*_TILED_LP.csv" found in %s', pwd);
end

for k = 1:numel(tilList)
    f_LP = tilList(k).name;

    % Parse STATE and AVAIL
    tok = regexp(f_LP, ...
      '^(.*?)_3p6_near_optimal_flattening_controlled_demand_MW_final_(\d+)_TILED_LP\.csv$', ...
      'tokens','once');
    if isempty(tok)
        fprintf('Skipping unrecognized filename: %s\n', f_LP);
        continue;
    end
    STATE = tok{1};
    AVAIL = tok{2};

    % Companions
    f_allEV = sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_allEV.csv', STATE);
    f_3p6   = sprintf('%s_3p6_near_optimal_flattening_controlled_demand_MW_final_%s.csv', STATE, AVAIL);
    f_mobN  = sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_3p6_near_optimal_flattening_mobility_full.csv', STATE);

    if ~exist(f_allEV,'file') || ~exist(f_3p6,'file') || ~exist(f_mobN,'file')
        fprintf('[%s avail=%s] Missing a needed file. Skipping.\n', STATE, AVAIL);
        continue;
    end

    % --- Load (clean headers; delete 2nd row where required) ---
    T_allEV = read_dailywide_any(f_allEV, true,  true);   % EVu (MW)
    T_3p6   = read_dailywide_any(f_3p6,   false, true);   % original 3p6 (MW)
    T_LP    = read_dailywide_any(f_LP,    false, true);   % LP-tiled (MW)
    T_mobN  = read_dailywide_any(f_mobN,  true,  true);   % normalised mobility (unitless)

    % --- To hourly timetables ---
    TT_allEV = dailyWide_to_hourlyTT(T_allEV, 'EVu');
    TT_3p6   = dailyWide_to_hourlyTT(T_3p6,   'EV3p6');
    TT_LP    = dailyWide_to_hourlyTT(T_LP,    'EVlp');
    TT_mobN  = dailyWide_to_hourlyTT(T_mobN,  'xmob');

    % --- Align ALL to a single common axis (four-way intersection) ---
    [TTm1, TT3 ] = align_intersection(TT_mobN, TT_3p6);   % mob ∩ 3p6
    [TTm2, TTlp] = align_intersection(TTm1,    TT_LP);    % ∩ LP
    [TTm3, TTu ] = align_intersection(TTm2,    TT_allEV); % ∩ EVu
    [TT3f,  ~]   = align_intersection(TT3,  TTm3);
    [TTlpf, ~]   = align_intersection(TTlp, TTm3);

    t    = TTm3.Time;
    xmob = TTm3.xmob;        % unitless mobility
    EV3  = TT3f.EV3p6;       % 3p6 composite (MW)
    EVlp = TTlpf.EVlp;       % LP-tiled composite (MW)
    EVu  = TTu.EVu;          % uncontrolled EV (MW)

    % --- Rebuild Vmob via per-year 70% energy rule ---
    Y = year(t);
    Vmob = zeros(size(xmob));
    for yy = unique(Y).'
        idxY = (Y==yy);
        Emob = sum(xmob(idxY));                 % mobility "energy"
        E70  = 0.70 * sum(EVu(idxY));           % 70% of uncontrolled EV energy
        if Emob > 0
            s07 = E70 / Emob;
            Vmob(idxY) = s07 * xmob(idxY);      % MW
        else
            Vmob(idxY) = 0;
        end
    end

    % --- Vflex traces ---
    Vflex_3p6 = EV3  - Vmob;
    Vflex_LP  = EVlp - Vmob;

    % --- Figure: three subplots (2024, 2040, 2050) ---
    nY  = numel(YearsToPlot);
    fig = figure('Color','w','Visible',FigureVisible);
    fig.Position(3) = 1100; fig.Position(4) = 300 + 220*nY;

    tlo = tiledlayout(fig, nY, 1, 'TileSpacing','compact', 'Padding','compact');
    title(tlo, sprintf('%s | Vflex Only (per-year 70%% energy) | avail=%s', STATE, AVAIL), 'Interpreter','none');

    for yi = 1:nY
        yy = YearsToPlot(yi);
        idxW = pick_one_clean_week(t, yy, TargetMonth);
        if ~any(idxW), idxW = pick_first_clean_168h_in_year(t, yy); end

        ax = nexttile(tlo); hold(ax,'on');
        if any(idxW)
            pos = find(idxW); if numel(pos) > 168, pos = pos(1:168); end
            plot(ax, t(pos), Vflex_3p6(pos), '-', 'LineWidth', LW_fx_o);
            plot(ax, t(pos), Vflex_LP(pos),  '-', 'LineWidth', LW_fx_lp);
            grid(ax,'on'); box(ax,'on'); ylabel(ax,'MW');
            spanStr = sprintf('%s – %s', datestr(t(pos(1))), datestr(t(pos(end))));
            title(ax, sprintf('First clean 168h — July %d (%s)', yy, spanStr), 'Interpreter','none');
            if yi == nY, xlabel(ax,'Time'); end
            legend(ax, 'Original 3p6 Vflex','LP-tiled Vflex', 'Location','best');
        else
            axis(ax,'off'); text(0.5,0.5,sprintf('No clean 168h for %d', yy), ...
                'HorizontalAlignment','center','Parent',ax);
        end
    end

    outPng = sprintf('%s_avail%s_Vflex_JulyFirstWeek_2024_2040_2050_ENERGY70.png', STATE, AVAIL);
    drawnow; exportgraphics(fig, outPng, 'Resolution', DPI);
    fprintf('[%s avail=%s] Saved %s\n', STATE, AVAIL, outPng);
    close(fig);
end

fprintf('\nAll done.\n');

% ============================ HELPERS ============================

function T = read_dailywide_any(fname, deleteSecondRow, forceHeader27)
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
            T.Properties.VariableNames(1:27) = newNames; %#ok<AGROW>
        end
    end

    % ensure numeric hours
    for k = 4:27
        if ~isnumeric(T{:,k})
            T{:,k} = str2double(string(T{:,k}));
        end
    end
end


function TT = dailyWide_to_hourlyTT(T, varname)
    Y=T.Year; M=T.Month; D=T.Day; nDays=height(T);
    t  = NaT(nDays*24,1); y  = zeros(nDays*24,1); p=1;
    for i=1:nDays
        base = datetime(Y(i),M(i),D(i),0,0,0);
        hrs  = (0:23)'; ti = base + hours(hrs); vi = T{i,4:27}.';
        t(p:p+23)=ti; y(p:p+23)=vi; p=p+24;
    end
    TT = timetable(t, y, 'VariableNames', {varname});
    bad = isnat(TT.t) | isnan(TT.(varname)); if any(bad), TT(bad,:) = []; end
    TT = sortrows(TT); TT.Properties.DimensionNames={'Time','Vars'};
end

function [TTa, TTb] = align_intersection(TTa, TTb)
    t_common = intersect(TTa.Time, TTb.Time);
    TTa = sortrows(TTa(ismember(TTa.Time, t_common), :));
    TTb = sortrows(TTb(ismember(TTb.Time, t_common), :));
end

function idxWeek = pick_one_clean_week(t, yearVal, monthVal)
    idxWeek=false(size(t)); idxYM=(year(t)==yearVal)&(month(t)==monthVal);
    if ~any(idxYM), return; end
    tt=t(idxYM); basePos=find(idxYM); dlist=unique(day(tt),'stable');
    for k=1:numel(dlist)-6
        daysWin=dlist(k:k+6); localMask=ismember(day(tt),daysWin);
        pos=basePos(localMask);
        if numel(pos)>=168
            pos=pos(1)+(0:167);
            if pos(end)<=numel(t)&&all(hours(diff(t(pos)))==1)
                idxWeek(pos)=true; return;
            end
        end
    end
end

function idx168 = pick_first_clean_168h_in_year(t, yearVal)
    idx168=false(size(t)); idxY=(year(t)==yearVal); posY=find(idxY);
    for start=1:(numel(posY)-168)
        pos=posY(start)+(0:167);
        if pos(end)<=numel(t)&&all(hours(diff(t(pos)))==1)
            idx168(pos)=true; return;
        end
    end
end

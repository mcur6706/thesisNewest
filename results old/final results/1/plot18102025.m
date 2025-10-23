%% =========================================================================
%  plot_solution_with_rtpv.m
%  Reads a MAST solution CSV and a RooftopPV_Traces_ByBus_*.csv, aligns time,
%  and produces:
%   (1) Generation + Storage + Rooftop PV stacked plot
%   (2) Unserved demand plot (+ optional top-k by-bus stack)
%  Meg C. — 2025-10-18
%% =========================================================================

%% === USER INPUTS =========================================================
solDir       = pwd;                             % folder to search for solution_* if name not absolute
userSolution = 'solution_5.csv';               % e.g. 'solution_17.csv' or '' to auto-pick
userRTPV     = 'RooftopPV_Traces_ByBus_5.csv'; % e.g. 'RooftopPV_Traces_ByBus_X.csv' or '' to auto-pick

% Optional extras (set paths to '' to skip)
csm_path  = '';           % 'csmDemand_sorted.csv' (optional)
psm_path  = '';           % 'psmDemand_sorted.csv' (optional)

includePV = true;         % turn rooftop PV overlay ON/OFF
plotUD_by_bus = false;    % also show top-k unserved demand buses stacked
topK = 10;                % when enabled

%% === RESOLVE SOLUTION FILE ==============================================
solFile = '';
if ~isempty(userSolution)
    if exist(userSolution,'file')
        solFile = userSolution;
    elseif exist(fullfile(solDir,userSolution),'file')
        solFile = fullfile(solDir,userSolution);
    else
        warning('User-specified solution not found: %s. Will auto-pick.', userSolution);
    end
end

if isempty(solFile)
    candidates = {};

    if exist(fullfile(solDir,'solution_latest.csv'),'file')
        candidates{end+1} = fullfile(solDir,'solution_latest.csv');
    end

    copyList = dir(fullfile(solDir, '*solution*copy*.csv'));
    copyList = copyList(~[copyList.isdir]);
    [~,ix] = sort([copyList.datenum], 'ascend');
    copyList = copyList(ix);
    candidates = [candidates, fullfile({copyList.folder},{copyList.name})];

    solList = dir(fullfile(solDir, 'solution_*.csv'));
    solList = solList(~[solList.isdir]);
    [~, ix] = sort([solList.datenum], 'ascend');
    solList = solList(ix);
    candidates = [candidates, fullfile({solList.folder},{solList.name})];

    assert(~isempty(candidates), 'No solution CSVs found in %s.', solDir);
    solFile = candidates{end};
end

fprintf('[info] Using solution CSV: %s\n', solFile);

%% === RESOLVE RTPV FILE (optional/autopick) ===============================
rtpvFile = '';
if includePV
    if ~isempty(userRTPV) && exist(userRTPV,'file')
        rtpvFile = userRTPV;
    else
        guess = dir(fullfile(solDir, 'RooftopPV_Traces_ByBus*.csv'));
        guess = guess(~[guess.isdir]);
        if ~isempty(guess)
            [~,ix] = sort([guess.datenum], 'ascend');
            rtpvFile = fullfile(guess(ix(end)).folder, guess(ix(end)).name);
        end
    end
    if ~isempty(rtpvFile)
        fprintf('[info] Using Rooftop PV CSV: %s\n', rtpvFile);
    else
        warning('includePV=true but RooftopPV_Traces_ByBus_*.csv not found. PV overlay will be skipped.');
        includePV = false;
    end
end

%% === LOAD SOLUTION =======================================================
T = readtable(solFile);
vnames = T.Properties.VariableNames;

% Time axis from solution
[time_sol, dtHours_sol] = local_parse_time(T);

% Fallback if no time detected: index
if isempty(time_sol)
    time_sol = (1:height(T))';
    dtHours_sol = 1;
end

% Ensure column vector
if isrow(time_sol), time_sol = time_sol.'; end

% Infer generation block: Pwr_Gen_var_*
isGenCol = startsWith(vnames, 'Pwr_Gen_var_');
assert(any(isGenCol), 'No Pwr_Gen_var_* columns found in solution CSV.');
genData  = T{:, isGenCol};
genNames = vnames(isGenCol);

% Order technologies by substring
order = [];
order = [order, find(contains(genNames,'BrCoal','IgnoreCase',true))];
order = [order, find(contains(genNames,'BlackCoal','IgnoreCase',true))];
order = [order, find(contains(genNames,'CCGT','IgnoreCase',true))];
order = [order, find(contains(genNames,'Gas','IgnoreCase',true))];
order = [order, find(contains(genNames,'Hydro','IgnoreCase',true))];
order = [order, find(contains(genNames,'Wind','IgnoreCase',true))];
order = [order, find(contains(genNames,'Solar','IgnoreCase',true))];

genData_sorted  = genData(:, order);
genNames_sorted = genNames(order);

% Colour palette (same as your original)
pal = struct('BrCoal',[0.55 0.27 0.07],'BlackCoal',[0.1 0.1 0.1],'CCGT',[0.00 0.70 0.85], ...
             'Gas',[0.0 0.8 0.8],'Hydro',[0.0 0.45 0.9],'Wind',[0.0 0.6 0.0], ...
             'Solar',[1.0 0.4 0.0],'Default',[0.5 0.5 0.5]);

blackIdx = find(contains(genNames_sorted,'BlackCoal','IgnoreCase',true));
nBlack   = numel(blackIdx);
colorsA  = zeros(numel(genNames_sorted),3);
for i = 1:numel(genNames_sorted)
    nm = genNames_sorted{i};
    if contains(nm,'BrCoal','IgnoreCase',true),    colorsA(i,:) = pal.BrCoal;
    elseif contains(nm,'BlackCoal','IgnoreCase',true)
        base = pal.BlackCoal;
        if nBlack>1
            k = find(blackIdx==i);
            f = 0.75 + 0.25*(k-1)/max(1,nBlack-1);
            colorsA(i,:) = base*f + (1-f);
        else
            colorsA(i,:) = base;
        end
    elseif contains(nm,'CCGT','IgnoreCase',true),  colorsA(i,:) = pal.CCGT;
    elseif contains(nm,'Gas','IgnoreCase',true),   colorsA(i,:) = pal.Gas;
    elseif contains(nm,'Hydro','IgnoreCase',true), colorsA(i,:) = pal.Hydro;
    elseif contains(nm,'Wind','IgnoreCase',true),  colorsA(i,:) = pal.Wind;
    elseif contains(nm,'Solar','IgnoreCase',true), colorsA(i,:) = pal.Solar;
    else,                                          colorsA(i,:) = pal.Default;
    end
end

%% === STORAGE (solution columns only) =====================================
isEV_chg  = startsWith(vnames,'EV_P_chrg_')     | startsWith(vnames,'P_chrg_EV_');
isEV_dis  = startsWith(vnames,'EV_P_dischrg_')  | startsWith(vnames,'P_dischrg_EV_');
isUTY_chg = startsWith(vnames,'P_chrg_')        & ~isEV_chg;
isUTY_dis = startsWith(vnames,'P_dischrg_')     & ~isEV_dis;

sumCols = @(mask) (any(mask) * sum(T{:,mask},2,'omitnan'));  % returns 0 if no cols
p_ev_dis   = sumCols(isEV_dis);     % MW
p_ev_chg   = sumCols(isEV_chg);     % MW
p_bess_dis = sumCols(isUTY_dis);    % MW
p_bess_chg = sumCols(isUTY_chg);    % MW

p_ev_chg_neg   = -p_ev_chg;         % for below-axis fill
p_bess_chg_neg = -p_bess_chg;

%% === OPTIONAL: Demand (external sources) =================================
totalDemand = [];
if ~isempty(csm_path) && ~isempty(psm_path) && exist(csm_path,'file') && exist(psm_path,'file')
    csm = readtable(csm_path);  psm = readtable(psm_path);
    [t_csm,~] = local_parse_time(csm);
    [t_psm,~] = local_parse_time(psm);
    if isempty(t_csm), t_csm = (1:height(csm))'; end
    if isempty(t_psm), t_psm = (1:height(psm))'; end

    % Align both to solution time by interpolation
    totalDemand = local_align_and_sum({t_csm, t_psm}, {csm.Demand, psm.Demand}, time_sol);
end

%% === ROOFTOP PV: from RooftopPV_Traces_ByBus_*.csv =======================
rooftopPV = [];
if includePV && ~isempty(rtpvFile)
    R = readtable(rtpvFile);
    % Identify PV columns:
    %   Preference 1: 'Total_RooftopPV'
    %   Preference 2: sum columns that look like bus traces (N_*, NSW_*, etc.)
    [t_rtpv, dtHours_rtpv] = local_parse_time(R);

    % Find numeric trace columns likely to be buses
    vR = R.Properties.VariableNames;
    isNumCol = varfun(@isnumeric, R, 'OutputFormat','uniform');
    looksBus = startsWith(vR,'N_','IgnoreCase',true) | ...
               startsWith(vR,'NSW_','IgnoreCase',true) | ...
               startsWith(vR,'VIC_','IgnoreCase',true) | ...
               startsWith(vR,'QLD_','IgnoreCase',true) | ...
               startsWith(vR,'SA_','IgnoreCase',true)  | ...
               startsWith(vR,'TAS_','IgnoreCase',true);

    if ismember('Total_RooftopPV', vR)
        pv_raw = R.('Total_RooftopPV');
    elseif any(looksBus & isNumCol)
        pv_raw = sum(R{:, looksBus & isNumCol}, 2, 'omitnan');
    else
        % Fallback: try all numeric columns except obvious coord columns
        ignoreKeys = ismember(vR, {'Year','Month','Day','Hour','Time','Datetime','DateTime','date','time'});
        fallMask = isNumCol & ~ignoreKeys;
        assert(any(fallMask), 'Could not identify rooftop PV columns in %s.', rtpvFile);
        pv_raw = sum(R{:, fallMask}, 2, 'omitnan');
        warning('Summed numeric columns as rooftop PV (no explicit bus/Total_RooftopPV found).');
    end

    % Align PV to solution time
    if isempty(t_rtpv)
        t_rtpv = (1:numel(pv_raw))';
    end
    rooftopPV = local_align_series(t_rtpv, pv_raw, time_sol);
end

%% === PLOT 1: Generation + Storage + Rooftop PV ===========================
figure('Name','Generation + Storage + Rooftop PV'); clf;
h = area(time_sol, genData_sorted);
for i = 1:numel(h)
    h(i).FaceColor   = colorsA(i,:);
    h(i).EdgeColor   = 'k';
    h(i).LineWidth   = 0.5;
    h(i).DisplayName = genNames_sorted{i};
end
hold on;

base = sum(genData_sorted,2,'omitnan');

% Utility BESS discharge (top band)
if any(p_bess_dis)
    top = base + p_bess_dis;
    fill([time_sol; flipud(time_sol)], [base; flipud(top)], [0.40 0.00 0.40], ...
        'FaceAlpha',0.80,'EdgeColor','none','DisplayName','Utility Storage (Discharge)');
    base = top;
end

% EV discharge
if any(p_ev_dis)
    top = base + p_ev_dis;
    fill([time_sol; flipud(time_sol)], [base; flipud(top)], [0.85 0.60 0.85], ...
        'FaceAlpha',0.90,'EdgeColor','none','DisplayName','EV Fleet (Discharge)');
    base = top;
end

% Rooftop PV (top band with outline)
if ~isempty(rooftopPV)
    topPV = base + rooftopPV;
    fill([time_sol; flipud(time_sol)], [base; flipud(topPV)], [1.0 1.0 0.0], ...
        'FaceAlpha',0.80,'EdgeColor','k','LineWidth',0.8,'DisplayName','Rooftop PV');
end

% Storage charging below zero
if any(p_bess_chg)
    fill([time_sol; flipud(time_sol)], [zeros(size(time_sol)); flipud(-p_bess_chg)], [0.40 0.00 0.40], ...
        'FaceAlpha',0.60,'EdgeColor','none','DisplayName','Utility Storage (Charge)');
end
if any(p_ev_chg)
    fill([time_sol; flipud(time_sol)], [zeros(size(time_sol)); flipud(-p_ev_chg)], [0.85 0.60 0.85], ...
        'FaceAlpha',0.70,'EdgeColor','none','DisplayName','EV Fleet (Charge)');
end

xlabel('Time'); ylabel('Power (MW)');
title('Generation Dispatch + Rooftop PV');
legend('show','Interpreter','none','Location','eastoutside');
grid on; hold off;

%% === PLOT 2: Unserved Demand (total + optional by-bus) ===================
udMask = contains(lower(vnames), 'unserved_demand_n_');
UD_total_t = zeros(height(T),1);
E_unserved_MWh = 0;

if any(udMask)
    UD_bus = T{:, udMask};                 % MW per timestep per bus
    UD_total_t = sum(UD_bus, 2, 'omitnan');% MW total
    E_unserved_MWh = sum(UD_total_t,'omitnan') * dtHours_sol;

    figure('Name','Unserved Demand (total)'); clf;
    area(time_sol, UD_total_t, 'FaceAlpha',0.35, 'EdgeColor','none');
    grid on; xlabel('Time'); ylabel('Unserved Demand (MW)');
    title(sprintf('Unserved Demand per Timestep  (EENS = %.1f MWh)', E_unserved_MWh));

    if plotUD_by_bus
        eByBus = sum(UD_bus,1,'omitnan') * dtHours_sol;  % MWh per bus
        [~, idx] = sort(eByBus, 'descend');
        keep = min(topK, size(UD_bus,2));
        figure('Name','Unserved Demand (top buses, stacked)'); clf;
        area(time_sol, UD_bus(:, idx(1:keep)));
        colormap(parula(keep));
        grid on; xlabel('Time'); ylabel('Unserved Demand (MW)');
        legNames = vnames(udMask);
        legend(legNames(idx(1:keep)), 'Interpreter','none','Location','eastoutside');
        title(sprintf('Unserved Demand by Bus (Top %d) — total = %.1f MWh', keep, E_unserved_MWh));
    end
else
    warning('No unserved_demand_N_* columns found in %s.', solFile);
end

%% ========================= LOCAL HELPERS =================================
function [t, dtHours] = local_parse_time(T)
% Try to infer a time vector t (datetime or numeric) and dtHours from a table.
    v = T.Properties.VariableNames;
    t = [];
    dtHours = [];

    % 1) Existing datetime-like column names
    cand = {'Time','Datetime','DateTime','time','datetime','timestamp','Timestamp'};
    for i = 1:numel(cand)
        if ismember(cand{i}, v)
            col = T.(cand{i});
            % Convert string/cellstr to datetime if it looks like time
            if iscell(col) || isstring(col)
                try
                    col = datetime(col);
                catch
                    % leave as-is if cannot convert
                end
            end
            if isdatetime(col)
                t = col;
                break;
            elseif isnumeric(col)
                t = col;
                break;
            end
        end
    end

    % 2) Year/Month/Day[/Hour]
    if isempty(t)
        hasY = ismember('Year', v) || ismember('YEAR', v);
        hasM = ismember('Month',v) || ismember('MONTH',v);
        hasD = ismember('Day', v) || ismember('DAY', v);
        if hasY && hasM && hasD
            y = pickcol(T,{'Year','YEAR'});
            m = pickcol(T,{'Month','MONTH'});
            d = pickcol(T,{'Day','DAY'});
            if ismember('Hour',v) || ismember('HOUR',v)
                h = pickcol(T,{'Hour','HOUR'});
            else
                h = zeros(height(T),1); % midnight steps (daily)
            end
            try
                t = datetime(double(y), double(m), double(d), double(h), 0, 0);
            catch
                t = []; % if malformed
            end
        end
    end

    % 3) Pure index fallback is handled by caller

    % Estimate dtHours
    if isdatetime(t)
        dd = diff(t);
        if ~isempty(dd)
            dtHours = hours(median(dd,'omitnan'));
        else
            dtHours = [];
        end
    elseif isnumeric(t) && ~isempty(t)
        dtHours = 1; % assume hourly index
    end
    if isempty(dtHours) || ~isfinite(dtHours) || dtHours<=0
        dtHours = 1;
    end
end

function s = pickcol(T, names)
% Return the first existing column (case-sensitive list); else [].
    s = [];
    for i = 1:numel(names)
        if ismember(names{i}, T.Properties.VariableNames)
            s = T.(names{i});
            return;
        end
    end
end

function yAlign = local_align_series(tSrc, ySrc, tRef)
% Align ySrc (at tSrc) onto tRef via interpolation (numeric or datetime).
    if isdatetime(tSrc) && isdatetime(tRef)
        % Convert to numeric serials to avoid datenum() deprecation noise
        xSrc = seconds(tSrc - tSrc(1));
        xRef = seconds(tRef - tSrc(1));
        yAlign = interp1(double(xSrc), double(ySrc), double(xRef), 'linear', 'extrap');
    else
        % Treat as numeric indices
        xSrc = (1:numel(ySrc))';
        if isnumeric(tRef)
            xRef = linspace(1, numel(ySrc), numel(tRef))';
        else
            % datetime ref but numeric src: map by length
            xRef = linspace(1, numel(ySrc), numel(tRef))';
        end
        yAlign = interp1(double(xSrc), double(ySrc), double(xRef), 'linear', 'extrap');
    end
end

function ySumAligned = local_align_and_sum(tList, yList, tRef)
% Align multiple (t,y) series to tRef and sum them.
    assert(numel(tList)==numel(yList), 'tList and yList must be same length.');
    acc = zeros(numel(tRef),1);
    for i = 1:numel(tList)
        yA = local_align_series(tList{i}, yList{i}, tRef);
        acc = acc + yA;
    end
    ySumAligned = acc;
end

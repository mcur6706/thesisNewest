%% batch_postmast_compare.m
% Baseline A = solution_1.csv (hard-coded)
% Compare A vs solution_x.csv for x = 2:19
% Skip first 24h; analyze overlap idx = 25 : min(height(A),height(B))
% Prints system metrics + per-battery usage tables, and saves plot/CSV.

clc; clear; close all;

%% ---------- User options ----------
baselineFile = 'solution_21.csv';
compareRange = 22:39;     % solution_2..solution_19
EveningStart = 16;       % 4 pm
EveningHours = 4;        % -> 8 pm
SavePlot     = true;
dtH          = 1;        % hours per row

if ~exist(baselineFile,'file')
    error('Missing baseline file: %s', baselineFile);
end

%% ---------- Load baseline once ----------
TA    = readtable(baselineFile);
Afull = extractSeries(TA);
nA    = height(TA);

%% ---------- Storage for combined results ----------
allRows = {};  % accumulate rows for combined summary

%% ---------- Loop over targets ----------
for x = compareRange
    targetFile = sprintf('solution_%d.csv', x);
    if ~exist(targetFile,'file')
        fprintf('Skipping: %s (not found)\n', targetFile);
        continue;
    end

    TB    = readtable(targetFile);
    Bfull = extractSeries(TB);

    nB   = height(TB);
    nMin = min(nA, nB);
    if nMin < 25
        fprintf('Skipping: %s (overlap beyond 24h too small: A=%d, B=%d)\n', targetFile, nA, nB);
        continue;
    end

    % Overlap slice after skipping first day
    idx = (25:nMin)';  
    A = subsetSeries(Afull, idx);
    B = subsetSeries(Bfull, idx);

    % ---------- System metrics ----------
    MA = compute_metrics(A, EveningStart, EveningHours);
    MB = compute_metrics(B, EveningStart, EveningHours);

    fprintf('\n=== %s (A=solution_1) vs (B=%s) | hours %d..%d ===\n', ...
        baselineFile, targetFile, idx(1), idx(end));

    rows = {
     'Residual peak (MW)',                 MA.residual_peak_MW,          MB.residual_peak_MW,          MA.residual_peak_MW - MB.residual_peak_MW,  '↓ better';
     'Firming @ peak (MW)',                MA.firming_at_peak_MW,        MB.firming_at_peak_MW,        MA.firming_at_peak_MW - MB.firming_at_peak_MW, 'context';
     'Firming GAP @ peak (MW)',            MA.firming_gap_at_peak_MW,    MB.firming_gap_at_peak_MW,    MA.firming_gap_at_peak_MW - MB.firming_gap_at_peak_MW, '↓ better';
     'Min net load (MW)',                  MA.min_net_load,              MB.min_net_load,              MB.min_net_load - MA.min_net_load,    'context';
     'Max 1h ramp up (MW/h)',              MA.max_ramp_up_1h,            MB.max_ramp_up_1h,            MA.max_ramp_up_1h - MB.max_ramp_up_1h,'↓ better';
     'Max 1h ramp down (MW/h)',            MA.max_ramp_dn_1h,            MB.max_ramp_dn_1h,            MA.max_ramp_dn_1h - MB.max_ramp_dn_1h,'↓ better';
     'Max 3h ramp up (MW/3h)',             MA.max_ramp_up_3h,            MB.max_ramp_up_3h,            MA.max_ramp_up_3h - MB.max_ramp_up_3h,'↓ better';
     'Max 3h ramp down (MW/3h)',           MA.max_ramp_dn_3h,            MB.max_ramp_dn_3h,            MA.max_ramp_dn_3h - MB.max_ramp_dn_3h,'↓ better';
     'Evening ramp (MW)',                  MA.evening_ramp,              MB.evening_ramp,              MA.evening_ramp - MB.evening_ramp,    '↓ better';
     'Net-load 95-5 spread (MW)',          MA.net_spread_95_5,           MB.net_spread_95_5,           MA.net_spread_95_5 - MB.net_spread_95_5,'↓ better';
     'VRE curtailment (MWh)',              MA.curtail_MWh,               MB.curtail_MWh,               MA.curtail_MWh - MB.curtail_MWh,      '↓ better';
     'Curtailment (% of VRE avail)',       MA.curtail_pct,               MB.curtail_pct,               MA.curtail_pct - MB.curtail_pct,      '↓ better';
     'Unserved energy (MWh)',              MA.uee_MWh,                   MB.uee_MWh,                   MA.uee_MWh - MB.uee_MWh,              '↓ better';
     'UEE hours (#)',                      MA.uee_hours,                 MB.uee_hours,                 MA.uee_hours - MB.uee_hours,          '↓ better';
    };
    deltaTable = cell2table(rows, 'VariableNames', ...
        {'Metric','A','B','A_minus_B','GoodDirection'});
    disp(deltaTable);

    % ---------- Per-battery usage (A vs B), with NET = sum(P_chrg - P_dischrg) ----------
    BA = perBatteryUsage_userNet(A, dtH);   % table: Battery, NetUsed_MWh, Chg_MWh, Dis_MWh, PeakChg_MW, PeakDis_MW
    BB = perBatteryUsage_userNet(B, dtH);

    % union of battery names so missing = 0 and aligned
    allBatt = unique([BA.Battery; BB.Battery], 'stable');
    BA = outerJoinFill(BA, allBatt);
    BB = outerJoinFill(BB, allBatt);

    BattCompare = table( ...
        allBatt, ...
        BA.NetUsed_MWh, BB.NetUsed_MWh, BA.NetUsed_MWh - BB.NetUsed_MWh, ...
        BA.Chg_MWh,     BB.Chg_MWh,     BA.Chg_MWh     - BB.Chg_MWh, ...
        BA.Dis_MWh,     BB.Dis_MWh,     BA.Dis_MWh     - BB.Dis_MWh, ...
        BA.PeakChg_MW,  BB.PeakChg_MW,  BA.PeakChg_MW  - BB.PeakChg_MW, ...
        BA.PeakDis_MW,  BB.PeakDis_MW,  BA.PeakDis_MW  - BB.PeakDis_MW, ...
        'VariableNames', {'Battery', ...
          'A_NetUsed_MWh','B_NetUsed_MWh','Delta_NetUsed_AminusB', ...
          'A_Chg_MWh','B_Chg_MWh','Delta_Chg_AminusB', ...
          'A_Dis_MWh','B_Dis_MWh','Delta_Dis_AminusB', ...
          'A_PeakChg_MW','B_PeakChg_MW','Delta_PeakChg_AminusB', ...
          'A_PeakDis_MW','B_PeakDis_MW','Delta_PeakDis_AminusB'});
    disp('--- Per-battery NET energy used (sum(P_chrg - P_dischrg)) ---');
    disp(BattCompare);

    outBattCsv = sprintf('postmast_battery_usage_solution_1_vs_%s.csv', erase(targetFile,'.csv'));
    writetable(BattCompare, outBattCsv);
    fprintf('Saved per-battery usage CSV: %s\n', outBattCsv);

    % ---------- Combined summary row (system-level) ----------
    allRows(end+1, :) = { ...
        targetFile, idx(1), idx(end), ...
        MA.residual_peak_MW, MB.residual_peak_MW, MA.residual_peak_MW - MB.residual_peak_MW, ...
        MA.firming_gap_at_peak_MW, MB.firming_gap_at_peak_MW, MA.firming_gap_at_peak_MW - MB.firming_gap_at_peak_MW, ...
        MA.max_ramp_up_1h, MB.max_ramp_up_1h, MA.max_ramp_up_1h - MB.max_ramp_up_1h, ...
        MA.net_spread_95_5, MB.net_spread_95_5, MA.net_spread_95_5 - MB.net_spread_95_5, ...
        MA.evening_ramp, MB.evening_ramp, MA.evening_ramp - MB.evening_ramp, ...
        MA.curtail_MWh, MB.curtail_MWh, MA.curtail_MWh - MB.curtail_MWh, ...
        MA.curtail_pct, MB.curtail_pct, MA.curtail_pct - MB.curtail_pct, ...
        MA.uee_MWh, MB.uee_MWh, MA.uee_MWh - MB.uee_MWh ...
        };

    % ---------- Plots ----------
    if SavePlot
        % Hardened plotting to avoid export errors
        f = figure('Color','w','Position',[100 100 1200 520], 'Visible','on');
        try
            opengl software;    % avoid GPU/driver quirks
        catch
        end
        set(f,'Renderer','opengl');

        t = idx;

        subplot(1,2,1);
        plot(t, A.net_load, 'LineWidth',1.1); hold on;
        plot(t, B.net_load, 'LineWidth',1.1);
        xlabel('Hour index'); ylabel('MW'); 
        title('Net load (Demand - VRE)');
        legend('A: solution_1',['B: ' erase(targetFile,'.csv')], 'Location','best');

        subplot(1,2,2);
        plot(t(2:end), diff(A.net_load), 'LineWidth',1.1); hold on;
        plot(t(2:end), diff(B.net_load), 'LineWidth',1.1);
        xlabel('Hour index'); ylabel('MW/h'); title('1-hour net-load ramp');
        legend('A: solution_1',['B: ' erase(targetFile,'.csv')], 'Location','best');

        out = sprintf('postmast_compare_solution_1_vs_%s_overlap_h%dto%d.png', ...
                      erase(targetFile,'.csv'), idx(1), idx(end));
        saveFigureSafe(f, out, 150);
        % close(f); % optionally close after saving
    end
end

%% ---------- Combined summary (system-level only) ----------
if ~isempty(allRows)
    Combined = cell2table(allRows, 'VariableNames', {
        'TargetFile','HourStart','HourEnd', ...
        'ResidualPeak_A','ResidualPeak_B','Delta_ResidualPeak_AminusB', ...
        'FirmGapPeak_A','FirmGapPeak_B','Delta_FirmGapPeak_AminusB', ...
        'Max1hUp_A','Max1hUp_B','Delta_Max1hUp_AminusB', ...
        'Spread95_5_A','Spread95_5_B','Delta_Spread_AminusB', ...
        'EveningRamp_A','EveningRamp_B','Delta_EveningRamp_AminusB', ...
        'CurtailMWh_A','CurtailMWh_B','Delta_CurtailMWh_AminusB', ...
        'CurtailPct_A','CurtailPct_B','Delta_CurtailPct_AminusB', ...
        'UEEMWh_A','UEEMWh_B','Delta_UEEMWh_AminusB' ...
    });
    Combined = sortrows(Combined, 'Delta_ResidualPeak_AminusB','descend');
    fprintf('\n================== Combined Summary (A = solution_1) ==================\n');
    disp(Combined);
else
    fprintf('\nNo comparisons completed.\n');
end

%% ===================== helpers =====================

function Ssub = subsetSeries(S, idx)
Ssub = S;
fields = fieldnames(S);
for i = 1:numel(fields)
    v = S.(fields{i});
    if ~isempty(v) && isvector(v) && numel(v) >= max(idx)
        Ssub.(fields{i}) = v(idx);
    end
end
end

function S = extractSeries(T)
% Builds:
%   S.net_load, S.vreAv, S.curt, S.uee
%   S.batt.names, S.batt.P_dis (MW), S.batt.P_chg (MW) from P_dischrg_*, P_chrg_*
names = T.Properties.VariableNames;

% Dispatched generation columns to identify VRE for net-load calc
isGen   = startsWith(names,'Pwr_Gen_var_');
genCols = names(isGen);

% VRE vs non-VRE for net-load (Demand - VRE)
isVRE = false(size(genCols));
for k = 1:numel(genCols)
    nm = genCols{k};
    isVRE(k) = contains(nm,'Wind','IgnoreCase',true) ...
            || contains(nm,'Solar','IgnoreCase',true) ...
            || contains(nm,'PV','IgnoreCase',true) ...
            || contains(nm,'Rooftop','IgnoreCase',true);
end
vreCols    = genCols(isVRE);
nonVreCols = genCols(~isVRE);

vreDisp    = rowSum(T, vreCols);
nonVreGen  = rowSum(T, nonVreCols);
curt       = rowSum(T, names(startsWith(names,'Pwr_curtailed_')));
uee        = rowSum(T, names(startsWith(names,'unserved_demand_')));

% Demand if present
demand = pick(T, {'Demand','OperationalDemand','OpDemand','TotalLoad','Load'}, []);
if isempty(demand), demand = vreDisp + nonVreGen; end
net_load = demand - vreDisp;
if all(net_load==0 | isnan(net_load)), net_load = nonVreGen; end

% Battery columns: P_dischrg_{name}, P_chrg_{name}
disMask = startsWith(names, 'P_dischrg_');
chgMask = startsWith(names, 'P_chrg_');
disCols = names(disMask);
chgCols = names(chgMask);

battNamesDis = erase(disCols, 'P_dischrg_');
battNamesChg = erase(chgCols, 'P_chrg_');
allBattNames = unique([battNamesDis(:); battNamesChg(:)], 'stable');

% Build aligned matrices (missing -> zeros)
H = height(T);
Pdis = zeros(H, numel(allBattNames));
Pchg = zeros(H, numel(allBattNames));
for i = 1:numel(allBattNames)
    nm = allBattNames{i};
    jD = find(strcmp(disCols, ['P_dischrg_' nm]), 1);
    jC = find(strcmp(chgCols, ['P_chrg_' nm]), 1);
    if ~isempty(jD), Pdis(:,i) = T{:, disCols{jD}}; end
    if ~isempty(jC), Pchg(:,i) = T{:, chgCols{jC}}; end
end

% Package
S.time        = pick(T, {'Time','time','Hour','t'}, []);
S.net_load    = net_load;
S.vreAv       = vreDisp + curt;
S.curt        = curt;
S.uee         = uee;

S.batt.names  = allBattNames;
S.batt.P_dis  = Pdis;   % MW
S.batt.P_chg  = Pchg;   % MW
end

function x = pick(T, aliases, requiredFlag)
x = [];
for k = 1:numel(aliases)
    j = find(strcmpi(T.Properties.VariableNames, aliases{k}), 1, 'first');
    if ~isempty(j), x = T{:,j}; break; end
end
if isempty(x) && isequal(requiredFlag,'required')
    error('Required column missing: %s', strjoin(aliases,', '));
end
if ~isempty(x) && ~isvector(x), x = sum(x,2); end
end

function M = compute_metrics(S, EveningStart, EveningHours)
N = numel(S.net_load);

% Ramps
d1 = diff(S.net_load);                 
w3 = movsum(d1, 3-1); w3 = w3(2:end);  

% Evening ramp window
h0 = EveningStart; H = EveningHours;
idx = (mod((1:N)'-1,24) >= h0) & (mod((1:N)'-1,24) < h0+H);
evening_ramp = NaN;
if any(idx)
    t = find(idx);
    blocks = splitBlocks(t);
    evRamps = zeros(numel(blocks),1);
    for b=1:numel(blocks)
        seg = blocks{b};
        evRamps(b) = S.net_load(seg(end)) - S.net_load(seg(1));
    end
    evening_ramp = max(evRamps); 
end

% Curtail / UEE
curt_MWh = sum(zeroIfEmpty(S.curt),'omitnan');
vre_MWh  = sum(zeroIfEmpty(S.vreAv),'omitnan');
curt_pct = NaN; 
if vre_MWh > 0, curt_pct = 100 * curt_MWh / vre_MWh; end
uee_MWh   = sum(zeroIfEmpty(S.uee),'omitnan');
uee_hours = sum(zeroIfEmpty(S.uee) > 0,'omitnan');

% Residual peak and firming gap (firming availability not wired here)
[residual_peak_MW, ~] = max(S.net_load,[],'omitnan');
firming_at_peak_MW     = NaN;
firming_gap_at_peak_MW = NaN;

% Package
M = struct();
M.residual_peak_MW         = residual_peak_MW;
M.firming_at_peak_MW       = firming_at_peak_MW;
M.firming_gap_at_peak_MW   = firming_gap_at_peak_MW;
M.min_net_load             = min(S.net_load,[],'omitnan');
M.net_spread_95_5          = pct(S.net_load,95) - pct(S.net_load,5);
M.max_ramp_up_1h           = max([0; d1],[],'omitnan');
M.max_ramp_dn_1h           = abs(min([0; d1],[],'omitnan'));
M.max_ramp_up_3h           = max([0; w3],[],'omitnan');
M.max_ramp_dn_3h           = abs(min([0; w3],[],'omitnan'));
M.evening_ramp             = evening_ramp;
M.curtail_MWh              = curt_MWh;
M.curtail_pct              = curt_pct;
M.uee_MWh                  = uee_MWh;
M.uee_hours                = uee_hours;
end

function Tuse = perBatteryUsage_userNet(S, dtH)
% Per-battery usage with user definition:
% NetUsed_MWh = sum_t (P_chrg - P_dischrg) * dtH
names = S.batt.names;
Pdis  = S.batt.P_dis;   % MW
Pchg  = S.batt.P_chg;   % MW

if isempty(names)
    Tuse = table(string.empty, [], [], [], [], [], ...
        'VariableNames', {'Battery','NetUsed_MWh','Chg_MWh','Dis_MWh','PeakChg_MW','PeakDis_MW'});
    return;
end

Chg_MWh      = sum(Pchg, 1, 'omitnan')' * dtH;   % Σ P_chrg
Dis_MWh      = sum(Pdis, 1, 'omitnan')' * dtH;   % Σ P_dischrg
NetUsed_MWh  = Chg_MWh - Dis_MWh;                % your definition
PeakChg_MW   = max(Pchg, [], 1, 'omitnan')';
PeakDis_MW   = max(Pdis, [], 1, 'omitnan')';

Tuse = table(string(names(:)), NetUsed_MWh, Chg_MWh, Dis_MWh, PeakChg_MW, PeakDis_MW, ...
    'VariableNames', {'Battery','NetUsed_MWh','Chg_MWh','Dis_MWh','PeakChg_MW','PeakDis_MW'});
end

function Tfill = outerJoinFill(Tin, allNames)
% Ensure all batteries exist; fill missing with zeros and align order.
allNames = string(allNames(:));
if isempty(Tin)
    z = zeros(numel(allNames), 5);
    Tfill = table(allNames, z(:,1), z(:,2), z(:,3), z(:,4), z(:,5), ...
        'VariableNames', {'Battery','NetUsed_MWh','Chg_MWh','Dis_MWh','PeakChg_MW','PeakDis_MW'});
    return;
end
Tin.Battery = string(Tin.Battery);
missing = setdiff(allNames, Tin.Battery, 'stable');
if ~isempty(missing)
    z = zeros(numel(missing), width(Tin)-1);
    Tin = [Tin; table(missing, z(:,1), z(:,2), z(:,3), z(:,4), z(:,5), ...
        'VariableNames', Tin.Properties.VariableNames)];
    Tin.Battery = string(Tin.Battery);
end
[~, order] = ismember(allNames, Tin.Battery);
Tfill = Tin(order, :);
end

function s = rowSum(T, cols)
if isempty(cols), s = zeros(height(T),1);
else, s = sum(T{:,cols}, 2, 'omitnan');
end
end

function y = zeroIfEmpty(x)
if isempty(x), y = zeros(0,1); else, y = x; end
end

function blocks = splitBlocks(t)
if isempty(t), blocks = {[]}; return; end
d = diff(t) > 1;
edges = [0; find(d); numel(t)];
blocks = cell(numel(edges)-1,1);
for i=1:numel(blocks)
    blocks{i} = t(edges(i)+1 : edges(i+1));
end
end

function v = pct(x,p)
x = x(:);
try, v = prctile(x, p);
catch, v = quantile(x, p/100);
end
end

%% ---------- Safe figure exporter ----------
function saveFigureSafe(f, outPng, dpi)
    if nargin < 3, dpi = 150; end
    if ~ishghandle(f) || ~strcmp(get(f,'Type'),'figure')
        warning('saveFigureSafe:InvalidFigure','Figure handle invalid. Skipping save for %s', outPng);
        return;
    end
    try
        set(f,'Visible','on');          % use 'off' if desired
        set(f,'Renderer','opengl');
        drawnow; drawnow limitrate;
        pause(0.02);
        exportgraphics(f, outPng, 'Resolution', dpi);
        return;
    catch ME1
        warning('exportgraphics failed: %s. Falling back to print...', ME1.message);
        try
            print(f, outPng, '-dpng', sprintf('-r%d', dpi));
            return;
        catch ME2
            warning('print fallback failed: %s. Falling back to getframe...', ME2.message);
            try
                drawnow;
                fr = getframe(f);
                imwrite(fr.cdata, outPng);
                return;
            catch ME3
                warning('getframe fallback failed: %s. Could not save %s', ME3.message, outPng);
            end
        end
    end
end

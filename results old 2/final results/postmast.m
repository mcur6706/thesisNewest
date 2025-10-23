%% batch_postmast_compare.m
% Baseline A = solution_1.csv
% Compare A vs solution_x.csv for x = 2:19
% Skip first 24h, analyze overlap: idx = 25 : min(height(A),height(B))
% Prints per-pair tables + one combined summary. Saves a plot per pair if desired.

clc; clear; close all;

%% ---------- User options ----------
baselineFile = 'solution_1.csv';
compareRange = 2:19;     % solution_2..solution_19
EveningStart = 16;       % 4 pm
EveningHours = 4;        % -> 8 pm
SavePlot     = true;

if ~exist(baselineFile,'file')
    error('Missing baseline file: %s', baselineFile);
end

%% ---------- Load baseline once ----------
TA = readtable(baselineFile);
Afull = extractSeries(TA);
nA    = height(TA);

%% ---------- Storage for combined results ----------
allRows = {};  % accumulate rows for combined table

%% ---------- Loop over targets ----------
for x = compareRange
    targetFile = sprintf('solution_%d.csv', x);
    if ~exist(targetFile,'file')
        fprintf('Skipping: %s (not found)\n', targetFile);
        continue;
    end

    TB = readtable(targetFile);
    Bfull = extractSeries(TB);

    nB = height(TB);
    nMin = min(nA, nB);
    if nMin < 25
        fprintf('Skipping: %s (overlap beyond 24h too small: A=%d, B=%d)\n', targetFile, nA, nB);
        continue;
    end

    % Overlap slice after skipping first day
    idx = (25:nMin)';  
    A = subsetSeries(Afull, idx);
    B = subsetSeries(Bfull, idx);

    % Compute metrics
    MA = compute_metrics(A, EveningStart, EveningHours);
    MB = compute_metrics(B, EveningStart, EveningHours);

    % ----- Per-pair table -----
    fprintf('\n=== %s (A=solution_1) vs (B=%s) | hours %d..%d ===\n', ...
        baselineFile, targetFile, idx(1), idx(end));
    rows = {
     'Peak net load (MW)',             MA.peak_net_load,             MB.peak_net_load,             MA.peak_net_load - MB.peak_net_load,  '↓ better';
     'Min net load (MW)',              MA.min_net_load,              MB.min_net_load,              MB.min_net_load - MA.min_net_load,    'context';
     'Max 1h ramp up (MW/h)',          MA.max_ramp_up_1h,            MB.max_ramp_up_1h,            MA.max_ramp_up_1h - MB.max_ramp_up_1h,'↓ better';
     'Max 1h ramp down (MW/h)',        MA.max_ramp_dn_1h,            MB.max_ramp_dn_1h,            MA.max_ramp_dn_1h - MB.max_ramp_dn_1h,'↓ better';
     'Max 3h ramp up (MW/3h)',         MA.max_ramp_up_3h,            MB.max_ramp_up_3h,            MA.max_ramp_up_3h - MB.max_ramp_up_3h,'↓ better';
     'Max 3h ramp down (MW/3h)',       MA.max_ramp_dn_3h,            MB.max_ramp_dn_3h,            MA.max_ramp_dn_3h - MB.max_ramp_dn_3h,'↓ better';
     'Evening ramp (MW)',              MA.evening_ramp,              MB.evening_ramp,              MA.evening_ramp - MB.evening_ramp,    '↓ better';
     'Net-load 95-5 spread (MW)',      MA.net_spread_95_5,           MB.net_spread_95_5,           MA.net_spread_95_5 - MB.net_spread_95_5,'↓ better';
     'VRE curtailment (MWh)',          MA.curtail_MWh,               MB.curtail_MWh,               MA.curtail_MWh - MB.curtail_MWh,      '↓ better';
     'Curtailment (% of VRE avail)',   MA.curtail_pct,               MB.curtail_pct,               MA.curtail_pct - MB.curtail_pct,      '↓ better';
     'Unserved energy (MWh)',          MA.uee_MWh,                   MB.uee_MWh,                   MA.uee_MWh - MB.uee_MWh,              '↓ better';
     'UEE hours (#)',                  MA.uee_hours,                 MB.uee_hours,                 MA.uee_hours - MB.uee_hours,          '↓ better';
    };
    deltaTable = cell2table(rows, 'VariableNames', ...
        {'Metric','A','B','A_minus_B','GoodDirection'});
    disp(deltaTable);

    % ----- Combined summary row -----
    allRows(end+1, :) = { ...
        targetFile, idx(1), idx(end), ...
        MA.peak_net_load, MB.peak_net_load, MA.peak_net_load - MB.peak_net_load, ...
        MA.max_ramp_up_1h, MB.max_ramp_up_1h, MA.max_ramp_up_1h - MB.max_ramp_up_1h, ...
        MA.net_spread_95_5, MB.net_spread_95_5, MA.net_spread_95_5 - MB.net_spread_95_5, ...
        MA.evening_ramp, MB.evening_ramp, MA.evening_ramp - MB.evening_ramp, ...
        MA.curtail_MWh, MB.curtail_MWh, MA.curtail_MWh - MB.curtail_MWh, ...
        MA.curtail_pct, MB.curtail_pct, MA.curtail_pct - MB.curtail_pct, ...
        MA.uee_MWh, MB.uee_MWh, MA.uee_MWh - MB.uee_MWh, ...
        MA.uee_hours, MB.uee_hours, MA.uee_hours - MB.uee_hours };

    % ----- Plot per pair -----
    if SavePlot
        f = figure('Color','w','Position',[100 100 1200 500]);
        t = idx;
        subplot(1,2,1);
        plot(t, A.net_load, 'LineWidth',1.1); hold on;
        plot(t, B.net_load, 'LineWidth',1.1);
        xlabel('Hour index'); ylabel('MW'); title('Net load (proxy = non-VRE dispatch)');
        legend('A: solution_1',['B: ' targetFile], 'Location','best');

        subplot(1,2,2);
        plot(t(2:end), diff(A.net_load), 'LineWidth',1.1); hold on;
        plot(t(2:end), diff(B.net_load), 'LineWidth',1.1);
        xlabel('Hour index'); ylabel('MW/h'); title('1-hour net-load ramp');
        legend('A: solution_1',['B: ' targetFile], 'Location','best');

        out = sprintf('postmast_compare_solution_1_vs_%s_overlap_h%dto%d.png', ...
                      erase(targetFile,'.csv'), idx(1), idx(end));
        exportgraphics(f, out, 'Resolution',150);
        fprintf('Saved plot: %s\n', out);
    end
end

%% ---------- Combined summary ----------
if ~isempty(allRows)
    Combined = cell2table(allRows, 'VariableNames', {
        'TargetFile','HourStart','HourEnd', ...
        'Peak_A','Peak_B','Delta_Peak_AminusB', ...
        'Max1hUp_A','Max1hUp_B','Delta_Max1hUp_AminusB', ...
        'Spread95_5_A','Spread95_5_B','Delta_Spread_AminusB', ...
        'EveningRamp_A','EveningRamp_B','Delta_EveningRamp_AminusB', ...
        'CurtailMWh_A','CurtailMWh_B','Delta_CurtailMWh_AminusB', ...
        'CurtailPct_A','CurtailPct_B','Delta_CurtailPct_AminusB', ...
        'UEEMWh_A','UEEMWh_B','Delta_UEEMWh_AminusB', ...
        'UEEHours_A','UEEHours_B','Delta_UEEHours_AminusB' ...
    });

    % Sort by peak reduction (largest positive A-B first)
    Combined = sortrows(Combined, 'Delta_Peak_AminusB', 'descend');

    fprintf('\n================== Combined Summary (A = solution_1) ==================\n');
    disp(Combined);

    % Optional: write to CSV
    % writetable(Combined, 'postmast_combined_summary_vs_solution_1.csv');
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
% For files with Pwr_Gen_var_*, Pwr_curtailed_*, unserved_demand_*.
names = T.Properties.VariableNames;
isGen   = startsWith(names,'Pwr_Gen_var_');
genCols = names(isGen);

% Tag VRE (edit/add heuristics if needed)
isVRE = false(size(genCols));
for k = 1:numel(genCols)
    nm = genCols{k};
    isVRE(k) = contains(nm,'Wind','IgnoreCase',true) ...
            || contains(nm,'Solar','IgnoreCase',true) ...
            || contains(nm,'PV','IgnoreCase',true);
end
vreCols    = genCols(isVRE);
nonVreCols = genCols(~isVRE);

S.time     = pick(T, {'Time','time','Hour','t'}, []);
vreDisp    = rowSum(T, vreCols);
nonVreGen  = rowSum(T, nonVreCols);
curt       = rowSum(T, names(startsWith(names,'Pwr_curtailed_')));
uee        = rowSum(T, names(startsWith(names,'unserved_demand_')));

% Net-load proxy = residual supplied by conventional fleet
S.net_load = nonVreGen;

% Curtailment % uses VRE_available = dispatched + curtailed
S.vreAv    = vreDisp + curt;
S.curt     = curt;
S.uee      = uee;

% Placeholders (not used here)
S.price    = [];
S.charge   = [];
S.dis      = [];
S.load     = [];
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
d1 = diff(S.net_load);                 % 1h
w3 = movsum(d1, 3-1); w3 = w3(2:end);  % ~3h total change

% Evening ramp within the slice (mod 24 on the subset)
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
    evening_ramp = max(evRamps); % MW
end

% Curtail / UEE
curt_MWh = sum(zeroIfEmpty(S.curt),'omitnan');
vre_MWh  = sum(zeroIfEmpty(S.vreAv),'omitnan');
curt_pct = NaN; 
if vre_MWh > 0, curt_pct = 100 * curt_MWh / vre_MWh; end
uee_MWh   = sum(zeroIfEmpty(S.uee),'omitnan');
uee_hours = sum(zeroIfEmpty(S.uee) > 0,'omitnan');

% Package metrics
M = struct();
M.peak_net_load            = max(S.net_load,[],'omitnan');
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

function s = rowSum(T, cols)
if isempty(cols), s = zeros(height(T),1);
else, s = sum(T{:,cols}, 2, 'omitnan');
end
end

function v = pct(x,p)
x = x(:);
try, v = prctile(x, p);
catch, v = quantile(x, p/100);
end
end

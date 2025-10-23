function postmastversion2()
% Compare TWO solutions with model-aware firming headroom.
% - Reads generator/storage capacities from the model workbook
% - ALIGNs storage by name (union of model & solution names)
% - Computes firming headroom at peak/min and coverage vs ramp requirements
%
% OUTPUT:
% - Console tables (system metrics + headroom coverage)
% - One PNG plot (net-load + ramps)
% - One CSV with per-battery usage comparison

clc; clear; close all;

%==== User options (edit these) ====
modelXlsxName = '2050_newest_scaled_3p6_100percent.xlsx';   % <- name only
modelXlsx     = fullfile(fileparts(pwd), 'models2', modelXlsxName);
sheetGen      = 'Generator data';
sheetStor     = 'Utility Storage Data';

fileA       = 'solution_40.csv';      % baseline (A)
fileB       = 'solution_52.csv';      % comparison (B)

EveningStart = 16;    % 4 pm
EveningHours = 4;     % -> 8 pm
dtH          = 1;     % hours per row
SavePlot     = true;
dpi          = 150;

% Which generators are "firming"?
FIRMING_TOKENS = ["Gas","OCGT","CCGT","Hydro","Pumped","Battery"];  % gen side
% What counts as VRE (for net-load = Demand - VRE_dispatch)?
VRE_TOKENS     = ["Wind","Solar","PV","Rooftop"];

% Headroom target at peak (for 'firming gap @ peak')
TargetHeadroom_MW = 1000;  % set to 0 to disable the "gap" notion

% Optional column name hints in the model workbook
Col_Pmax_hints     = ["Pmax","Maximum Capacity","Max Capacity (MW)","Nameplate (MW)"];
Col_MinGen_hints   = ["Pmin","Minimum Stable Output (MW)","Min Gen (MW)"];
Col_Ru_hints       = ["Ramp Up (MW/h)","RU (MW/h)","RampUp"];
Col_Rd_hints       = ["Ramp Down (MW/h)","RD (MW/h)","RampDown"];
Col_Fuel_hints     = ["Fuel","Type","Technology"];

Col_Stor_Pdis_hints = ["Max Discharge Power (MW)","Rated Power (MW)","Discharge Power (MW)"];
Col_Stor_Pchg_hints = ["Max Charge Power (MW)","Charge Power (MW)"];

% ---- NaN-safe sum helper (replaces nansum) ----
sum_omitnan = @(x, varargin) sum(x, varargin{:}, 'omitnan');

%% ===================== Load model workbook =====================
fprintf('[info] Reading model workbook: %s\n', modelXlsx);
G = readtable(modelXlsx, 'Sheet', sheetGen,  'VariableNamingRule','preserve');
U = readtable(modelXlsx, 'Sheet', sheetStor, 'VariableNamingRule','preserve');

gNameCol = mustPick(G, ["Generator Name","Name","Unit Name","Generator"]);
sNameCol = mustPick(U, ["Utility Storage Name","Name","Storage Name","ID"]);

Gnames_model  = string(G.(gNameCol));
Snames_model  = string(U.(sNameCol));

% Model numeric columns
G_Pmax  = pickNumCol(G, Col_Pmax_hints);
G_Pmin  = pickNumCol(G, Col_MinGen_hints, 0);     % optional
G_Ru    = pickNumCol(G, Col_Ru_hints,     NaN);   % optional
G_Rd    = pickNumCol(G, Col_Rd_hints,     NaN);   % optional
G_Fuel  = pickStrCol(G, Col_Fuel_hints,   repmat("",height(G),1));

S_PdisMax_model = pickNumCol(U, Col_Stor_Pdis_hints, 0);
S_PchgMax_model = pickNumCol(U, Col_Stor_Pchg_hints, S_PdisMax_model); % default symmetric

% --- normalize shapes (columns) ---
G_Pmax = G_Pmax(:);
G_Pmin = G_Pmin(:);

%% ===================== Load solutions & discover storage names =====================
TA = readtable(fileA);  Afull = extractSeries(TA, VRE_TOKENS);
TB = readtable(fileB);  Bfull = extractSeries(TB, VRE_TOKENS);

% Storage names present in solutions
[storNamesA, ~, ~] = solutionStorageNames(TA);
[storNamesB, ~, ~] = solutionStorageNames(TB);

% ---- UNION of model & solution storage names (order: model first, then new) ----
Snames_all = union_ordered(Snames_model, union_ordered(storNamesA, storNamesB));

% Align model storage capacities to Snames_all (missing -> 0)
[S_PdisMax, S_PchgMax] = alignStorageCaps(Snames_all, Snames_model, S_PdisMax_model, S_PchgMax_model);

% Classify firming generators
isFirmingGen = containsFold(Gnames_model, FIRMING_TOKENS) | containsFold(G_Fuel, FIRMING_TOKENS);

% Align window (skip first 24h, use overlap)
nMin = min(height(TA), height(TB));
if nMin < 25, error('Too short to compare.'); end
idx = (25:nMin)';

A = subsetSeries(Afull, idx);
B = subsetSeries(Bfull, idx);

% Build mapping from model generators + aligned storage names to solution columns
mapA = makeDispatchMap(TA, Gnames_model, Snames_all);
mapB = makeDispatchMap(TB, Gnames_model, Snames_all);

%% ===================== Compute metrics (incl. NEW firming) =====================
MA = compute_metrics(A, EveningStart, EveningHours);
MB = compute_metrics(B, EveningStart, EveningHours);

% Time-of-peak indices
[~, tpkA] = max(A.net_load, [], 'omitnan');
[~, tpkB] = max(B.net_load, [], 'omitnan');

% ---- Generators headroom (UP) at peak
genDispA_pk = sumDispatchAt(TA, mapA.genCols, tpkA, Gnames_model); genDispA_pk = genDispA_pk(:);
genDispB_pk = sumDispatchAt(TB, mapB.genCols, tpkB, Gnames_model); genDispB_pk = genDispB_pk(:);

headroomGenA = sum_omitnan(max(0, G_Pmax(isFirmingGen) - genDispA_pk(isFirmingGen)));
headroomGenB = sum_omitnan(max(0, G_Pmax(isFirmingGen) - genDispB_pk(isFirmingGen)));

% ---- Storage headroom (UP via discharge) at peak
[storDisA_pk, storChgA_pk] = storAt(TA, mapA, tpkA, Snames_all);
[storDisB_pk, storChgB_pk] = storAt(TB, mapB, tpkB, Snames_all);
storDisA_pk = storDisA_pk(:); storChgA_pk = storChgA_pk(:);
storDisB_pk = storDisB_pk(:); storChgB_pk = storChgB_pk(:);

headroomStorUpA = sum_omitnan(max(0, S_PdisMax - storDisA_pk));
headroomStorUpB = sum_omitnan(max(0, S_PdisMax - storDisB_pk));

% ---- Storage headroom (DOWN via charge) at MIN net-load hour
[~, tminA] = min(A.net_load, [], 'omitnan');
[~, tminB] = min(B.net_load, [], 'omitnan');

[storDisA_min, storChgA_min] = storAt(TA, mapA, tminA, Snames_all);
[storDisB_min, storChgB_min] = storAt(TB, mapB, tminB, Snames_all);
storDisA_min = storDisA_min(:); storChgA_min = storChgA_min(:);
storDisB_min = storDisB_min(:); storChgB_min = storChgB_min(:);

headroomStorDnA = sum_omitnan(max(0, S_PchgMax - storChgA_min));
headroomStorDnB = sum_omitnan(max(0, S_PchgMax - storChgB_min));

% ---- Optional down headroom from firming gens if Pmin exists
downFirmGenA = NaN; downFirmGenB = NaN;
hasPmin = any(G_Pmin > 0);
if hasPmin
    genDispA_min = sumDispatchAt(TA, mapA.genCols, tminA, Gnames_model); genDispA_min = genDispA_min(:);
    genDispB_min = sumDispatchAt(TB, mapB.genCols, tminB, Gnames_model); genDispB_min = genDispB_min(:);
    downFirmGenA = sum_omitnan(max(0, genDispA_min(isFirmingGen) - G_Pmin(isFirmingGen)));
    downFirmGenB = sum_omitnan(max(0, genDispB_min(isFirmingGen) - G_Pmin(isFirmingGen)));
end

% ---- Write back to structures
MA.firming_at_peak_MW = headroomGenA + headroomStorUpA;
MB.firming_at_peak_MW = headroomGenB + headroomStorUpB;

if TargetHeadroom_MW > 0
    MA.firming_gap_at_peak_MW = TargetHeadroom_MW - MA.firming_at_peak_MW;
    MB.firming_gap_at_peak_MW = TargetHeadroom_MW - MB.firming_at_peak_MW;
else
    MA.firming_gap_at_peak_MW = NaN; MB.firming_gap_at_peak_MW = NaN;
end

MA.down_headroom_at_min_MW = sum_omitnan([headroomStorDnA; ifnan(downFirmGenA,0)]);
MB.down_headroom_at_min_MW = sum_omitnan([headroomStorDnB; ifnan(downFirmGenB,0)]);

% ---- Headroom series & coverage vs ramps (informative flexibility metrics)
HcovA = headroomCoverage(TA, A, mapA, Gnames_model, isFirmingGen, G_Pmax, S_PdisMax, S_PchgMax, Snames_all, sum_omitnan);
HcovB = headroomCoverage(TB, B, mapB, Gnames_model, isFirmingGen, G_Pmax, S_PdisMax, S_PchgMax, Snames_all, sum_omitnan);

%% ===================== Print system tables =====================
dispSystemCompare('=== System metrics (window) ===', MA, MB);
dispHeadroomCoverage('=== Headroom & ramp coverage (window) ===', HcovA, HcovB);

%% ===================== Per-battery usage table =====================
BA = perBatteryUsage_userNet(A, dtH);
BB = perBatteryUsage_userNet(B, dtH);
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
disp('--- Per-battery NET energy used (Σ(P_chrg − P_dischrg)) ---');
disp(BattCompare);

outBattCsv = sprintf('postmastV2_battery_usage_%s_vs_%s.csv', base(fileA), base(fileB));
writetable(BattCompare, outBattCsv);
fprintf('[saved] %s\n', outBattCsv);

%% ===================== Plot =====================
if SavePlot
    f = figure('Color','w','Position',[100 100 1200 520],'Visible','on');
    try, opengl software; catch, end
    set(f,'Renderer','opengl');

    t = idx;
    subplot(1,2,1);
    plot(t, A.net_load, 'LineWidth',1.1); hold on;
    plot(t, B.net_load, 'LineWidth',1.1);
    xlabel('Hour index'); ylabel('MW'); title('Net load (Demand - VRE)');
    legend(['A: ' base(fileA)], ['B: ' base(fileB)], 'Location','best');

    subplot(1,2,2);
    plot(t(2:end), diff(A.net_load), 'LineWidth',1.1); hold on;
    plot(t(2:end), diff(B.net_load), 'LineWidth',1.1);
    xlabel('Hour index'); ylabel('MW/h'); title('1-hour net-load ramp');

    outPng = sprintf('postmastV2_%s_vs_%s.png', base(fileA), base(fileB));
    saveFigureSafe(f, outPng, dpi);
end

end % main
%% ===================== helpers =====================

function [Snames_sol, disCols, chgCols] = solutionStorageNames(T)
names = T.Properties.VariableNames;
disCols = names(startsWith(names,'P_dischrg_'));
chgCols = names(startsWith(names,'P_chrg_'));
SnamesD  = erase(disCols, 'P_dischrg_');
SnamesC  = erase(chgCols, 'P_chrg_');
Snames_sol = unique([string(SnamesD(:)); string(SnamesC(:))], 'stable');
end

function [PdisMax_al, PchgMax_al] = alignStorageCaps(namesAligned, namesModel, PdisMax_model, PchgMax_model)
% Return capacity vectors aligned to namesAligned; fill missing with 0
PdisMax_al = zeros(numel(namesAligned),1);
PchgMax_al = zeros(numel(namesAligned),1);
[tf, loc] = ismember(namesAligned, string(namesModel));
PdisMax_model = PdisMax_model(:); PchgMax_model = PchgMax_model(:);
PdisMax_al(tf) = PdisMax_model(loc(tf));
PchgMax_al(tf) = PchgMax_model(loc(tf));
end

function out = union_ordered(a, b)
% Like union but preserves order: first all of a (unique), then new items from b
a = string(a(:)); b = string(b(:));
out = unique(a, 'stable');
b_only = setdiff(b, out, 'stable');
out = [out; b_only];
end

function name = base(p)
[~,name,~] = fileparts(p);
end

function tf = containsFold(str, tokens)
str = string(str);
tf = false(numel(str),1);
for k = 1:numel(tokens)
    tf = tf | contains(str, tokens(k), 'IgnoreCase', true);
end
end

function col = mustPick(T, aliases)
for k = 1:numel(aliases)
    if any(strcmpi(T.Properties.VariableNames, aliases{k}))
        col = aliases{k}; return;
    end
end
error('Required column not found. Tried: %s', strjoin(aliases,', '));
end

function v = pickNumCol(T, hints, defaultVal)
if nargin < 3, defaultVal = NaN; end
v = repmat(defaultVal, height(T), 1);
for k = 1:numel(hints)
    j = find(strcmpi(T.Properties.VariableNames, hints(k)),1);
    if ~isempty(j)
        vv = T{:,j};
        if ~isnumeric(vv), vv = str2double(string(vv)); end
        v = vv; return;
    end
end
end

function v = pickStrCol(T, hints, defaultVal)
v = defaultVal;
for k = 1:numel(hints)
    j = find(strcmpi(T.Properties.VariableNames, hints(k)),1);
    if ~isempty(j)
        v = string(T{:,j}); return;
    end
end
end

function map = makeDispatchMap(T, Gnames, SnamesAligned)
% Map model names to solution columns, for both generators and aligned storage names.
names = T.Properties.VariableNames;

% Generator dispatch columns
isGen   = startsWith(names,'Pwr_Gen_var_');
genCols = names(isGen);
genKeys = erase(genCols, 'Pwr_Gen_var_');

% Storage columns
disCols = names(startsWith(names,'P_dischrg_'));
chgCols = names(startsWith(names,'P_chrg_'));
disKeys = erase(disCols, 'P_dischrg_');
chgKeys = erase(chgCols, 'P_chrg_');

% Build index maps by exact match (fallback: contains)
map.genCols = strings(numel(Gnames),1);
for i=1:numel(Gnames)
    j = find(strcmp(string(genKeys), Gnames(i)), 1);
    if isempty(j), j = find(contains(string(genKeys), Gnames(i), 'IgnoreCase', true),1); end
    if ~isempty(j), map.genCols(i) = genCols{j}; else, map.genCols(i) = ""; end
end

map.disCols = strings(numel(SnamesAligned),1);
map.chgCols = strings(numel(SnamesAligned),1);
for i=1:numel(SnamesAligned)
    jd = find(strcmp(string(disKeys), SnamesAligned(i)), 1);
    if isempty(jd), jd = find(contains(string(disKeys), SnamesAligned(i), 'IgnoreCase', true),1); end
    jc = find(strcmp(string(chgKeys), SnamesAligned(i)), 1);
    if isempty(jc), jc = find(contains(string(chgKeys), SnamesAligned(i), 'IgnoreCase', true),1); end
    if ~isempty(jd), map.disCols(i) = disCols{jd}; else, map.disCols(i) = ""; end
    if ~isempty(jc), map.chgCols(i) = chgCols{jc}; else, map.chgCols(i) = ""; end
end
end

function v = sumDispatchAt(T, genCols, t, Gnames)
v = zeros(numel(Gnames),1);
for i=1:numel(Gnames)
    col = genCols(i);
    if col ~= "" && any(strcmp(T.Properties.VariableNames, col))
        v(i) = T{t, col};
    else
        v(i) = 0;
    end
end
end

function [pdis, pchg] = storAt(T, map, t, SnamesAligned)
pdis = zeros(numel(SnamesAligned),1);
pchg = zeros(numel(SnamesAligned),1);
for i=1:numel(SnamesAligned)
    cd = map.disCols(i);
    cc = map.chgCols(i);
    if cd ~= "" && any(strcmp(T.Properties.VariableNames, cd)), pdis(i) = T{t, cd}; end
    if cc ~= "" && any(strcmp(T.Properties.VariableNames, cc)), pchg(i) = T{t, cc}; end
end
end

function x = ifnan(x, val)
if isnan(x), x = val; end
end

function Ssub = subsetSeries(S, idx)
Ssub = S;
f = fieldnames(S);
for i=1:numel(f)
    v = S.(f{i});
    if ~isempty(v) && isvector(v) && numel(v) >= max(idx)
        Ssub.(f{i}) = v(idx);
    end
end
end

function S = extractSeries(T, VRE_TOKENS)
names = T.Properties.VariableNames;

% VRE dispatch
isGen   = startsWith(names,'Pwr_Gen_var_');
genCols = names(isGen);
isVRE = false(size(genCols));
for k = 1:numel(genCols)
    nm = genCols{k};
    isVRE(k) = any(containsFold(nm, VRE_TOKENS));
end
vreCols    = genCols(isVRE);
nonVreCols = genCols(~isVRE);

vreDisp    = rowSum(T, vreCols);
nonVreGen  = rowSum(T, nonVreCols);
curt       = rowSum(T, names(startsWith(names,'Pwr_curtailed_')));
uee        = rowSum(T, names(startsWith(names,'unserved_demand_')));

demand = pick(T, {'Demand','OperationalDemand','OpDemand','TotalLoad','Load'}, []);
if isempty(demand), demand = vreDisp + nonVreGen; end
net_load = demand - vreDisp;
if all(net_load==0 | isnan(net_load)), net_load = nonVreGen; end

S.time        = pick(T, {'Time','time','Hour','t'}, []);
S.net_load    = net_load;
S.vreAv       = vreDisp + curt;
S.curt        = curt;
S.uee         = uee;

% Battery matrices for per-battery usage
disMask = startsWith(names, 'P_dischrg_');
chgMask = startsWith(names, 'P_chrg_');
disCols = names(disMask);
chgCols = names(chgMask);
battNamesDis = erase(disCols, 'P_dischrg_');
battNamesChg = erase(chgCols, 'P_chrg_');
allBattNames = unique([battNamesDis(:); battNamesChg(:)], 'stable');
H = height(T);
Pdis = zeros(H, numel(allBattNames));
Pchg = zeros(H, numel(allBattNames));
for i=1:numel(allBattNames)
    nm = allBattNames{i};
    jD = find(strcmp(disCols, ['P_dischrg_' nm]), 1);
    jC = find(strcmp(chgCols, ['P_chrg_' nm]), 1);
    if ~isempty(jD), Pdis(:,i) = T{:, disCols{jD}}; end
    if ~isempty(jC), Pchg(:,i) = T{:, chgCols{jC}}; end
end
S.batt.names  = allBattNames;
S.batt.P_dis  = Pdis;
S.batt.P_chg  = Pchg;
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
d1 = diff(S.net_load);
w3 = movsum(d1, 3-1); w3 = w3(2:end);

% Evening ramp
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

curt_MWh = sum(zeroIfEmpty(S.curt),'omitnan');
vre_MWh  = sum(zeroIfEmpty(S.vreAv),'omitnan');
curt_pct = NaN; if vre_MWh > 0, curt_pct = 100 * curt_MWh / vre_MWh; end
uee_MWh   = sum(zeroIfEmpty(S.uee),'omitnan');
uee_hours = sum(zeroIfEmpty(S.uee) > 0,'omitnan');

M = struct();
M.residual_peak_MW         = max(S.net_load,[],'omitnan');
M.firming_at_peak_MW       = NaN;  % filled later
M.firming_gap_at_peak_MW   = NaN;  % filled later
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
M.down_headroom_at_min_MW  = NaN;  % filled later
end

function H = headroomCoverage(T, S, map, Gnames, isFirmingGen, G_Pmax, S_PdisMax, S_PchgMax, SnamesAligned, sum_omitnan)
H = struct();
H.up_headroom_MW   = zeros(numel(S.net_load),1);
H.dn_headroom_MW   = zeros(numel(S.net_load),1);

for t = 1:numel(S.net_load)
    gDisp = sumDispatchAt(T, map.genCols, t, Gnames); gDisp = gDisp(:);
    [sd, sc] = storAt(T, map, t, SnamesAligned);
    sd = sd(:); sc = sc(:);

    upGen  = sum_omitnan(max(0, G_Pmax(isFirmingGen) - gDisp(isFirmingGen)));
    upStor = sum_omitnan(max(0, S_PdisMax - sd));
    dnStor = sum_omitnan(max(0, S_PchgMax - sc));
    H.up_headroom_MW(t) = upGen + upStor;
    H.dn_headroom_MW(t) = dnStor;  % conservative (no gen down headroom unless you add Pmin)
end

r1 = [0; diff(S.net_load)];
r3 = movsum(r1, 3-1); r3 = r3(2:end);

H.p95_up_headroom = pct(H.up_headroom_MW,95);
H.p05_dn_headroom = pct(H.dn_headroom_MW,5);

H.p95_abs_ramp1   = pct(abs(r1),95);
H.p95_abs_ramp3   = pct(abs(r3),95);

H.coverage_1h     = H.p95_up_headroom / max(1, H.p95_abs_ramp1);
H.coverage_3h     = H.p95_up_headroom / max(1, H.p95_abs_ramp3);
H.symmetry_index  = min(H.p95_up_headroom, H.p05_dn_headroom) / max(1, max(H.p95_up_headroom, H.p05_dn_headroom));
end

function dispSystemCompare(titleStr, MA, MB)
fprintf('\n%s\n', titleStr);
rows = {
 'Residual peak (MW)',               MA.residual_peak_MW,         MB.residual_peak_MW,         MA.residual_peak_MW - MB.residual_peak_MW,  '↓ better';
 'Firming @ peak (MW)',              MA.firming_at_peak_MW,       MB.firming_at_peak_MW,       MA.firming_at_peak_MW - MB.firming_at_peak_MW, 'context';
 'Firming GAP @ peak (MW)',          MA.firming_gap_at_peak_MW,   MB.firming_gap_at_peak_MW,   MA.firming_gap_at_peak_MW - MB.firming_gap_at_peak_MW, '↓ better';
 'Min net load (MW)',                MA.min_net_load,             MB.min_net_load,             MB.min_net_load - MA.min_net_load,           'context';
 'Max 1h ramp up (MW/h)',            MA.max_ramp_up_1h,           MB.max_ramp_up_1h,           MA.max_ramp_up_1h - MB.max_ramp_up_1h,      '↓ better';
 'Max 1h ramp down (MW/h)',          MA.max_ramp_dn_1h,           MB.max_ramp_dn_1h,           MA.max_ramp_dn_1h - MB.max_ramp_dn_1h,      '↓ better';
 'Max 3h ramp up (MW/3h)',           MA.max_ramp_up_3h,           MB.max_ramp_up_3h,           MA.max_ramp_up_3h - MB.max_ramp_up_3h,      '↓ better';
 'Max 3h ramp down (MW/3h)',         MA.max_ramp_dn_3h,           MB.max_ramp_dn_3h,           MA.max_ramp_dn_3h - MB.max_ramp_dn_3h,      '↓ better';
 'Evening ramp (MW)',                MA.evening_ramp,             MB.evening_ramp,             MA.evening_ramp - MB.evening_ramp,          '↓ better';
 'Net-load 95-5 spread (MW)',        MA.net_spread_95_5,          MB.net_spread_95_5,          MA.net_spread_95_5 - MB.net_spread_95_5,     '↓ better';
 'VRE curtailment (MWh)',            MA.curtail_MWh,              MB.curtail_MWh,              MA.curtail_MWh - MB.curtail_MWh,            '↓ better';
 'Curtailment (%% of VRE avail)',    MA.curtail_pct,              MB.curtail_pct,              MA.curtail_pct - MB.curtail_pct,            '↓ better';
 'Unserved energy (MWh)',            MA.uee_MWh,                  MB.uee_MWh,                  MA.uee_MWh - MB.uee_MWh,                    '↓ better';
 'UEE hours (#)',                    MA.uee_hours,                MB.uee_hours,                MA.uee_hours - MB.uee_hours,                '↓ better';
 'Down headroom @ min (MW)',         MA.down_headroom_at_min_MW,  MB.down_headroom_at_min_MW,  MA.down_headroom_at_min_MW - MB.down_headroom_at_min_MW, '↑ better';
};
T = cell2table(rows, 'VariableNames', {'Metric','A','B','A_minus_B','GoodDirection'});
disp(T);
end

function dispHeadroomCoverage(titleStr, HA, HB)
fprintf('\n%s\n', titleStr);
rows = {
 'p95 Up headroom (MW)',     HA.p95_up_headroom,  HB.p95_up_headroom,  HA.p95_up_headroom - HB.p95_up_headroom,  '↑ better';
 'p05 Down headroom (MW)',   HA.p05_dn_headroom,  HB.p05_dn_headroom,  HA.p05_dn_headroom - HB.p05_dn_headroom,  '↑ better';
 'p95 |1h ramp| (MW/h)',     HA.p95_abs_ramp1,    HB.p95_abs_ramp1,    HA.p95_abs_ramp1 - HB.p95_abs_ramp1,      'context';
 'p95 |3h ramp| (MW/3h)',    HA.p95_abs_ramp3,    HB.p95_abs_ramp3,    HA.p95_abs_ramp3 - HB.p95_abs_ramp3,      'context';
 'Coverage 1h (upHeadroom/p95|ramp|)', HA.coverage_1h, HB.coverage_1h, HA.coverage_1h - HB.coverage_1h, '↑ better';
 'Coverage 3h (upHeadroom/p95|ramp|)', HA.coverage_3h, HB.coverage_3h, HA.coverage_3h - HB.coverage_3h, '↑ better';
 'Symmetry index (down vs up)',        HA.symmetry_index, HB.symmetry_index, HA.symmetry_index - HB.symmetry_index, '→1 best';
};
T = cell2table(rows, 'VariableNames', {'Metric','A','B','A_minus_B','GoodDirection'});
disp(T);
end

function Tuse = perBatteryUsage_userNet(S, dtH)
% Per-battery usage (user definition):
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
NetUsed_MWh  = Chg_MWh - Dis_MWh;                % user definition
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

function saveFigureSafe(f, outPng, dpi)
    if nargin < 3, dpi = 150; end
    if ~ishghandle(f) || ~strcmp(get(f,'Type'),'figure')
        warning('saveFigureSafe:InvalidFigure','Figure handle invalid. Skipping save for %s', outPng);
        return;
    end
    try
        set(f,'Visible','on'); set(f,'Renderer','opengl');
        drawnow; drawnow limitrate; pause(0.02);
        exportgraphics(f, outPng, 'Resolution', dpi);
    catch
        try, print(f, outPng, '-dpng', sprintf('-r%d', dpi));
        catch
            drawnow; fr = getframe(f); imwrite(fr.cdata, outPng);
        end
    end
    fprintf('[saved] %s\n', outPng);
end

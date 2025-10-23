% function make_all_final_demand_traces_2()
% % Build final demand traces (with-EV) for:
% %   1) Uncontrolled (scenario 1)
% %   2) Smart/coordinated charging (group 2)
% %   3) Partial V2G (group 3)
% %
% % Output folder (created in the current "main" directory):
% %   ./final demand traces 2/
% %
% % Input expectations (current folder = the "main" folder shown in your screenshots):
% %   {STATE}_RefYear_2023_STEP_CHANGE_POE10_withoutEV.csv
% %   {STATE}_uncontrolled/{STATE}_uncontrolled_EV_MW.csv
% %   {STATE}_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_reshapedCharging/*.csv  (…_MW.csv)
% %   {STATE}_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_partial_v2g/3p*/{STATE}_…_Vflex_scaled_{50|75|100}_composite_MW.csv
% 
% clc; root = pwd;
% 
% % ---------- create output folder ----------
% outDir = fullfile(root, 'final demand traces 2');
% if ~exist(outDir, 'dir'), mkdir(outDir); end
% 
% % ---------- discover states from available baselines ----------
% baseFiles = dir(fullfile(root, '*_RefYear_2023_STEP_CHANGE_POE10_withoutEV.csv'));
% assert(~isempty(baseFiles), 'No withoutEV baselines found in "%s".', root);
% 
% % --------- Group-2 rename map (from reshapedCharging token -> 2pN + out label) ---------
% % Only the tokens that you actually keep for Group 2 are mapped.
% G2_REMAP = struct( ...
%   'peak_clipping',                 {{'2p2','peak_clipping_controlled'}}, ...
%   'pv_firming_ramp',               {{'2p3','pv_firming_ramp_controlled'}}, ...
%   'workplace_daytime',             {{'2p4','workplace_daytime_charging_controlled'}}, ...
%   'night_valley_morning_support',  {{'2p5','night_valley_morning_discharge_controlled'}}, ...
%   'near_optimal_flattening',       {{'2p6','near_optimal_flattening_controlled'}} ...
% );
% % Any extra files in reshapedCharging (e.g., 'two_hump_commuter', 'after_work_evening_bump',
% % 'solar_soak_evening_v2g') will be ignored with a friendly warning.
% 
% for b = 1:numel(baseFiles)
%     basePath = fullfile(baseFiles(b).folder, baseFiles(b).name);
% 
%     % Parse STATE code (NSW/QLD/VIC/SA/TAS)
%     tok = regexp(baseFiles(b).name, '^([A-Z]{2,3})_RefYear_2023_', 'tokens', 'once');
%     if isempty(tok)
%         warning('Skip baseline (cannot parse state): %s', baseFiles(b).name);
%         continue;
%     end
%     STATE = tok{1};
%     fprintf('\n=== [%s] ===\n', STATE);
% 
%     % Load baseline (without EV)
%     Tbase = read_table_MW(basePath);
%     baseCols = 4:min(27, width(Tbase));
%     baseHourNames = Tbase.Properties.VariableNames(baseCols);
% 
%     % Also place a PVLITE-named baseline copy in the output folder so it appears alongside finals
%     pvliteSrc = fullfile(root, sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_OPSO_MODELLING_PVLITE.csv', STATE));
%     pvliteOut = fullfile(outDir, sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_OPSO_MODELLING_PVLITE.csv', STATE));
%     if isfile(pvliteSrc)
%         copyfile(pvliteSrc, pvliteOut);
%     else
%         % If you don't have the PVLITE CSV, export the withoutEV baseline under that name
%         writetable(Tbase, pvliteOut);
%     end
%     fprintf('  [0] Baseline copy -> %s\n', pvliteOut);
% 
%     %% ---------------- (1) UNCONTROLLED ----------------
%     unDir  = fullfile(root, sprintf('%s_uncontrolled', STATE));
%     unFile = fullfile(unDir,  sprintf('%s_uncontrolled_EV_MW.csv', STATE));
%     if isfile(unFile)
%         Tun = read_table_MW(unFile);
%         Tout = add_and_build(Tbase, Tun, baseHourNames);
%         outCsv = fullfile(outDir, sprintf('%s_uncontrolled_demand_MW_final.csv', STATE));
%         writetable(Tout, outCsv);
%         fprintf('  [1] Uncontrolled  -> %s\n', outCsv);
%     else
%         warning('  [1] Uncontrolled file not found: %s', unFile);
%     end
% 
%     %% ---------------- (2) SMART/COORDINATED (group 2) ----------------
%     rcFolder = fullfile(root, sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_reshapedCharging', STATE));
%     if isfolder(rcFolder)
%         scenFiles = dir(fullfile(rcFolder, sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_*_MW.csv', STATE)));
%         for i = 1:numel(scenFiles)
%             inCsv = fullfile(scenFiles(i).folder, scenFiles(i).name);
% 
%             % scenario token: between "..._EV_normalised_" and "_MW.csv"
%             m = regexp(scenFiles(i).name, ...
%                 sprintf('^%s_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_(.*)_MW\\.csv$', STATE), ...
%                 'tokens', 'once');
%             if isempty(m), continue; end
%             scenToken = m{1};  % e.g., 'peak_clipping'
% 
%             % strip optional "2pN_" if ever present
%             scenCore  = regexprep(scenToken, '^2p\\d+_', '');
% 
%             % map to your target 2p-code + printable suffix
%             if isfield(G2_REMAP, scenCore)
%                 meta = G2_REMAP.(scenCore);
%                 pcode   = meta{1};  % e.g., '2p2'
%                 outTail = meta{2};  % e.g., 'peak_clipping_controlled'
%             else
%                 fprintf('  [2] (skip) Unmapped Group-2 token: "%s"\n', scenCore);
%                 continue;
%             end
% 
%             Tctrl = read_table_MW(inCsv);
%             Tout = add_and_build(Tbase, Tctrl, baseHourNames);
% 
%             % >>> target naming (matches your screenshot) <<<
%             outCsv = fullfile(outDir, sprintf('%s_%s_%s_demand_MW_final.csv', STATE, pcode, outTail));
%             writetable(Tout, outCsv);
%             fprintf('  [2] Controlled   -> %s\n', outCsv);
%         end
%     else
%         warning('  [2] Reshaped-charging folder not found: %s', rcFolder);
%     end
% 
%     %% ---------------- (3) PARTIAL V2G (group 3) ----------------
%     v2gFolder = fullfile(root, sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_partial_v2g', STATE));
%     if isfolder(v2gFolder)
%         scenDirs = dir(fullfile(v2gFolder, '3p*'));
%         scenDirs = scenDirs([scenDirs.isdir]);
% 
%         for sdir = 1:numel(scenDirs)
%             scenName = scenDirs(sdir).name;                    % e.g., "3p6_near_optimal_flattening"
%             scenCore = regexprep(scenName, '^3p\\d+_', '');    % -> "near_optimal_flattening"
%             pcode    = regexp(scenName, '^(3p\d+)', 'match', 'once'); % -> "3p6"
% 
%             scenPath = fullfile(scenDirs(sdir).folder, scenName);
% 
%             for avail = [50 75 100]
%                 % files look like:
%                 % {STATE}_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_{scenName}_Vflex_scaled_{50|75|100}_composite_MW.csv
%                 compCsv = fullfile(scenPath, ...
%                     sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_%s_Vflex_scaled_%d_composite_MW.csv', ...
%                             STATE, scenName, avail));
%                 if ~isfile(compCsv)
%                     % allow alternative where {scenCore} might be used
%                     altCsv = fullfile(scenPath, ...
%                         sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_%s_Vflex_scaled_%d_composite_MW.csv', ...
%                                 STATE, scenCore, avail));
%                     if isfile(altCsv)
%                         compCsv = altCsv;
%                     else
%                         warning('  [3] Missing composite MW: %s', compCsv);
%                         continue;
%                     end
%                 end
% 
%                 Tv2g = read_table_MW(compCsv);
%                 Tout = add_and_build(Tbase, Tv2g, baseHourNames);
% 
%                 % >>> target naming (matches your screenshot) <<<
%                 outCsv = fullfile(outDir, ...
%                     sprintf('%s_%s_%s_Vflex_scaled_%d_demand_MW_final.csv', STATE, pcode, scenCore, avail));
%                 writetable(Tout, outCsv);
%                 fprintf('  [3] Partial V2G -> %s\n', outCsv);
%             end
%         end
%     else
%         warning('  [3] Partial-V2G folder not found: %s', v2gFolder);
%     end
% end
% 
% fprintf('\nAll done. Outputs in: %s\n', outDir);
% end
% 
% % ====================== Helpers ======================
% 
% function Tout = add_and_build(Tbase, Tev, baseHourNames)
% % Align by YEAR,MONTH,DAY (inner join), add EV (MW) to baseline (MW),
% % and return a table with YEAR,MONTH,DAY + 24 hour columns (MW).
%     dataColsB = 4:min(27, width(Tbase));
%     dataColsE = 4:min(27, width(Tev));
% 
%     [commonYMD, ia, ib] = intersect(Tbase{:,1:3}, Tev{:,1:3}, 'rows');
%     if isempty(commonYMD)
%         error('No overlapping dates between baseline and EV file.');
%     end
% 
%     B = Tbase{ia, dataColsB}; B = B(:,1:24);
%     E = Tev{ib,   dataColsE}; E = E(:,1:24);
% 
%     withEV = B + E;
% 
%     Tout = array2table(withEV, 'VariableNames', baseHourNames(1:24));
%     Tout = addvars(Tout, commonYMD(:,1), commonYMD(:,2), commonYMD(:,3), 'Before', 1);
%     Tout.Properties.VariableNames(1:3) = {'YEAR','MONTH','DAY'};
% end
% 
% function T = read_table_MW(fp)
% % Read a MW table with YEAR,MONTH,DAY + 24 hourly columns; trim junk rows.
%     T = readtable(fp);
%     if width(T) < 27
%         error('Expected YEAR,MONTH,DAY + 24 hours (>=27): %s', fp);
%     end
%     T.Properties.VariableNames(1:3) = {'YEAR','MONTH','DAY'};
%     dataCols = 4:min(27, width(T));
%     while height(T) >= 1
%         y = T{1,1}; m = T{1,2}; d = T{1,3};
%         badDate = any(isnan([y m d])) || any([y m d] <= 0) ...
%                || any(abs([y m d] - round([y m d])) > 1e-9);
%         row = T{1, dataCols(1:24)};
%         allZero = all(row == 0 | isnan(row));
%         if ~(badDate || allZero), break; end
%         T(1,:) = []; fprintf('  [trim] Dropped leading junk row in: %s\n', fp);
%     end
% end

% --- Make Group-2 file: 2p1 solar soak (controlled) FOR ALL STATES ---
% Writes (per state) into ./final demand traces 2/ :
%   {STATE}_2p1_solar_soak_evening_v2g_controlled_demand_MW_final.csv
%
% Header is NORMALISED to match your other files:
%   Year,Month,Day,1,2,3,...,24
%
% Assumes EV-only trace lives at:
%   ./{STATE}_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_reshapedCharging/
%     {STATE}_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_solar_soak_evening_v2g_MW.csv

clc; root = pwd;
STATES = {'NSW','VIC','QLD','SA','TAS'};     % adjust if needed
outDir = fullfile(root, 'final demand traces 2');
if ~exist(outDir,'dir'), mkdir(outDir); end

for s = 1:numel(STATES)
    STATE = STATES{s};
    fprintf('\n=== 2p1 solar soak: %s ===\n', STATE);

    % ---- baseline (prefer withoutEV, else PVLITE) ----
    base_noEV   = fullfile(root, sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_withoutEV.csv', STATE));
    base_pvlite = fullfile(root, sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_OPSO_MODELLING_PVLITE.csv', STATE));
    if isfile(base_noEV)
        Tbase = read_table_MW_anyheader(base_noEV);
    elseif isfile(base_pvlite)
        Tbase = read_table_MW_anyheader(base_pvlite);
    else
        warning('No baseline found for %s. Skipping.', STATE);
        continue
    end

    % ---- Group 2: 2p1 solar soak EV-only input ----
    g2Dir  = fullfile(root, sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_reshapedCharging', STATE));
    g2File = fullfile(g2Dir, sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_solar_soak_evening_v2g_MW.csv', STATE));
    if ~isfile(g2File)
        warning('Missing EV-only file for %s: %s (skipping)', STATE, g2File);
        continue
    end
    Tg2 = read_table_MW_anyheader(g2File);

    % ---- align on dates and build final demand ----
    [data, ymd] = align_and_add(Tbase, Tg2);

    % ---- NORMALISE HEADER to "Year,Month,Day,1..24" ----
    stdHeader = [{'Year','Month','Day'}, arrayfun(@num2str,1:24,'UniformOutput',false)];
    Tout = array2table(data, 'VariableNames', stdHeader(4:end));
    Tout = addvars(Tout, ymd(:,1), ymd(:,2), ymd(:,3), 'Before', 1);
    Tout.Properties.VariableNames(1:3) = {'Year','Month','Day'};

    % ---- save with target naming ----
    outCsv = fullfile(outDir, sprintf('%s_2p1_solar_soak_evening_v2g_controlled_demand_MW_final.csv', STATE));
    writetable(Tout, outCsv);
    fprintf('Wrote: %s\n', outCsv);
end

% ===== helpers =====
function T = read_table_MW_anyheader(fp)
    % Reads YEAR/Year + 24 hour columns; trims leading junk; returns table.
    T = readtable(fp);
    if width(T) < 27
        error('Expected Year/Month/Day + 24 hours (>=27): %s', fp);
    end
    % Normalise first three column names for internal use
    T.Properties.VariableNames(1:3) = {'YEAR','MONTH','DAY'};
    dataCols = 4:min(27, width(T));
    % Drop any leading junk/blank rows
    while height(T) >= 1
        y = T{1,1}; m = T{1,2}; d = T{1,3};
        badDate = any(isnan([y m d])) || any([y m d] <= 0) ...
               || any(abs([y m d] - round([y m d])) > 1e-9);
        row = T{1, dataCols(1:24)};
        allZero = all(row == 0 | isnan(row));
        if ~(badDate || allZero), break; end
        T(1,:) = [];
    end
end

function [withEV, commonYMD] = align_and_add(Tbase, Tev)
    % Align by Y/M/D, then add EV (MW) to baseline (MW), keep first 24 hours.
    dataColsB = 4:min(27, width(Tbase));
    dataColsE = 4:min(27, width(Tev));
    [commonYMD, ia, ib] = intersect(Tbase{:,1:3}, Tev{:,1:3}, 'rows');
    assert(~isempty(commonYMD), 'No overlapping dates between baseline and EV file.');
    B = Tbase{ia, dataColsB}; B = B(:,1:24);
    E = Tev{ib,   dataColsE}; E = E(:,1:24);
    withEV = B + E;
end

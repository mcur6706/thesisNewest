%% premast_batch_NSW_pairs.m — NSW baseline vs ALL NSW scenarios in folder
% Baseline is fixed. Scenarios = every CSV starting with 'NSW' except the baseline.
% Assumes CSV columns are [Year,Month,Day,1..24]. Header row (if any) is ignored.
%
% Outputs:
%   - premast_out_NSW_YYYY-MM/firstweek_..._<scenario>.png  (per scenario & year)
%   - premast_out_NSW_monthly/NSW_<scenario>_<YYYY>_<MM>_monthly_table.csv
%   - premast_out_NSW_monthly/NSW_monthly_summary_<timestamp>.csv (all scenarios)

clc; clear; close all;

%% === USER INPUTS ===
yearsToRun   = [2024 2040 2050];
monthsToRun  = [1 7];   % January & July
monthNames   = containers.Map({1,7},{'Jan','Jul'});

dtH          = 1;        % hours
topN         = 100;      % (kept for completeness)
evStart      = 16;       % evening ramp start hour (0..23)
evHrs        = 3;        % window length (hours)
weekStartIdx = 160;      % first-week plot start index within filtered month (1-based)

statePrefix  = 'NSW';

% ---- Fixed baseline (must exist) ----
baselineCsv  = 'NSW_uncontrolled_finalDemand_MW.csv';
% -------------------------------------

assert(exist(baselineCsv,'file')==2, 'Baseline not found: %s', baselineCsv);
fprintf('[info] NSW baseline: %s\n', baselineCsv);

% ---------- Find NSW scenario files ----------
allNSW = dir('NSW*.csv');
scenarioFiles = {};
for k = 1:numel(allNSW)
    f = allNSW(k).name;
    if strcmpi(f, baselineCsv), continue; end
    scenarioFiles{end+1} = f; %#ok<AGROW>
end
scenarioFiles = unique(scenarioFiles);
if isempty(scenarioFiles)
    error('No NSW* scenario CSVs found (excluding baseline).');
end
fprintf('[info] %d scenario files found.\n', numel(scenarioFiles));

% ---------- Load baseline once ----------
B = safeReadMatrix(baselineCsv);
assert(size(B,2) >= 27, 'Baseline CSV must be [Y,M,D,1..24].');
B = B(:,1:27);
[b_time_all, b_val_all] = wideToLongMatrix(B);

% ---------- Output dirs ----------
monthlyOutDir = 'premast_out_NSW_monthly';
if ~exist(monthlyOutDir,'dir'), mkdir(monthlyOutDir); end

allRowsMaster = table();  % master monthly summary across all scenarios

%% ================= Loop scenarios =================
for s = 1:numel(scenarioFiles)
    scenarioCsv = scenarioFiles{s};
    fprintf('\n================ SCENARIO: %s ================\n', scenarioCsv);
    assert(exist(scenarioCsv,'file')==2, 'Scenario not found: %s', scenarioCsv);

    % Load scenario
    R = safeReadMatrix(scenarioCsv);
    assert(size(R,2) >= 27, 'Scenario CSV must be [Y,M,D,1..24].');
    R = R(:,1:27);
    [r_time_all, r_val_all] = wideToLongMatrix(R);

    % ---------- First-week plots (July) per year ----------
    for targetYear = yearsToRun
        targetMonth = 7;
        outDir = sprintf('premast_out_%s_%04d-%02d', statePrefix, targetYear, targetMonth);
        if ~exist(outDir, 'dir'), mkdir(outDir); end

        bm = year(b_time_all)==targetYear & month(b_time_all)==targetMonth;
        rm = year(r_time_all)==targetYear & month(r_time_all)==targetMonth;

        [tCommon, ia, ib] = intersect(b_time_all(bm), r_time_all(rm));
        if isempty(tCommon)
            warning('[plot] No overlap in %04d-%02d for %s. Skipping first-week plot.', targetYear, targetMonth, scenarioCsv);
        else
            Db = b_val_all(bm); Db = Db(ia);
            Dr = r_val_all(rm); Dr = Dr(ib);

            [~, baseName] = fileparts(baselineCsv);
            [~, scenName] = fileparts(scenarioCsv);
            safeBase = regexprep(baseName, '[^\w\-]', '_');
            safeScen = regexprep(scenName, '[^\w\-]', '_');

            weekLen  = 168;
            startIdx = max(1, floor(weekStartIdx));
            endIdx   = min(startIdx + weekLen - 1, numel(tCommon));

            if startIdx <= numel(tCommon)
                tW  = tCommon(startIdx:endIdx);
                DbW = Db(startIdx:endIdx);
                DrW = Dr(startIdx:endIdx);

                figWeek = figure('Color','w','Position',[100 100 1100 600],'Visible','off');
                tiledlayout(2,1,'TileSpacing','compact','Padding','compact');

                nexttile; plot(tW, DbW, 'LineWidth',1.6); grid on;
                ylabel('Demand (MW)');
                title(sprintf('Baseline (%s) — First week (h %d to %d)', baseName, startIdx, endIdx), 'Interpreter','none');

                nexttile; plot(tW, DrW, 'LineWidth',1.6); grid on;
                ylabel('Demand (MW)'); xlabel(sprintf('Time (filtered %04d-%02d only)', targetYear, targetMonth));
                title(sprintf('Scenario (%s) — First week (h %d to %d)', scenName, startIdx, endIdx), 'Interpreter','none');

                drawnow; pause(0.05);
                outPng = fullfile(outDir, sprintf('firstweek_%s_%04d-%02d_h%03d-%03d_%s_vs_%s.png', ...
                                 statePrefix, targetYear, targetMonth, startIdx, endIdx, safeBase, safeScen));
                robustExport(figWeek, outPng, 'Resolution', 200);
                if isvalid(figWeek), close(figWeek); end
                fprintf('[plot] Saved: %s\n', outPng);
            end
        end
    end

    % ---------- Monthly daily-averaged summaries (Jan & Jul) ----------
    scenRows = table();
    for y = yearsToRun
        for m = monthsToRun
            bm = year(b_time_all)==y & month(b_time_all)==m;
            rm = year(r_time_all)==y & month(r_time_all)==m;

            [tCommon, ia, ib] = intersect(b_time_all(bm), r_time_all(rm));
            if isempty(tCommon)
                warning('[monthly] No overlap in %04d-%02d for %s. Skipping.', y, m, scenarioCsv);
                continue
            end
            Db = b_val_all(bm); Db = Db(ia);
            Dr = r_val_all(rm); Dr = Dr(ib);

            % Per-series daily-average metric structs
            Mb_day = dailyAverages(tCommon, Db, evStart, evHrs);
            Mr_day = dailyAverages(tCommon, Dr, evStart, evHrs);

            % Assemble table: Baseline/Scenario and Delta
            Tm = table(...
                string(scenarioCsv), y, m, string(monthNames(m)), ...
                Mb_day.AvgDailyPeak_MW,        Mr_day.AvgDailyPeak_MW,        Mr_day.AvgDailyPeak_MW - Mb_day.AvgDailyPeak_MW, ...
                Mb_day.AvgDailyEnergy_MWh,     Mr_day.AvgDailyEnergy_MWh,     Mr_day.AvgDailyEnergy_MWh - Mb_day.AvgDailyEnergy_MWh, ...
                Mb_day.AvgDailyMaxRamp_MWph,   Mr_day.AvgDailyMaxRamp_MWph,   Mr_day.AvgDailyMaxRamp_MWph - Mb_day.AvgDailyMaxRamp_MWph, ...
                Mb_day.AvgDailyRampP95_MWph,   Mr_day.AvgDailyRampP95_MWph,   Mr_day.AvgDailyRampP95_MWph - Mb_day.AvgDailyRampP95_MWph, ...
                Mb_day.AvgDailyEve3hRamp_MW,   Mr_day.AvgDailyEve3hRamp_MW,   Mr_day.AvgDailyEve3hRamp_MW - Mb_day.AvgDailyEve3hRamp_MW, ...
                Mb_day.LoadFactor_month,       Mr_day.LoadFactor_month,       Mr_day.LoadFactor_month - Mb_day.LoadFactor_month, ...
                'VariableNames', { ...
                    'Scenario','Year','Month','MonthName', ...
                    'Baseline_AvgDailyPeak_MW','Scenario_AvgDailyPeak_MW','Delta_AvgDailyPeak_MW', ...
                    'Baseline_AvgDailyEnergy_MWh','Scenario_AvgDailyEnergy_MWh','Delta_AvgDailyEnergy_MWh', ...
                    'Baseline_AvgDailyMaxRamp_MWph','Scenario_AvgDailyMaxRamp_MWph','Delta_AvgDailyMaxRamp_MWph', ...
                    'Baseline_AvgDailyRampP95_MWph','Scenario_AvgDailyRampP95_MWph','Delta_AvgDailyRampP95_MWph', ...
                    'Baseline_AvgDailyEve3hRamp_MW','Scenario_AvgDailyEve3hRamp_MW','Delta_AvgDailyEve3hRamp_MW', ...
                    'Baseline_LoadFactor_month','Scenario_LoadFactor_month','Delta_LoadFactor_month' ...
                });

            % Save per-scenario-month CSV
            baseScenName = regexprep(scenarioCsv, '[^\w\-]', '_');
            perMonthCsv = fullfile(monthlyOutDir, sprintf('%s_%s_%04d_%02d_monthly_table.csv', statePrefix, baseScenName, y, m));
            writetable(Tm, perMonthCsv);
            fprintf('[monthly] Saved: %s\n', perMonthCsv);

            scenRows = [scenRows; Tm]; %#ok<AGROW>

            % Console print (compact)
            printHeader(sprintf('Monthly Daily-Average — %s | %s %04d-%s', baseScenName, statePrefix, y, monthNames(m)));
            printRow('Avg daily peak (MW)',       Tm.Baseline_AvgDailyPeak_MW,     Tm.Scenario_AvgDailyPeak_MW,     Tm.Delta_AvgDailyPeak_MW);
            printRow('Avg daily energy (MWh)',    Tm.Baseline_AvgDailyEnergy_MWh,  Tm.Scenario_AvgDailyEnergy_MWh,  Tm.Delta_AvgDailyEnergy_MWh);
            printRow('Avg daily max ramp (MW/h)', Tm.Baseline_AvgDailyMaxRamp_MWph,Tm.Scenario_AvgDailyMaxRamp_MWph,Tm.Delta_AvgDailyMaxRamp_MWph);
            printRow('Avg daily p95 ramp (MW/h)', Tm.Baseline_AvgDailyRampP95_MWph,Tm.Scenario_AvgDailyRampP95_MWph,Tm.Delta_AvgDailyRampP95_MWph);
            printRow('Avg eve 3h ramp (MW)',      Tm.Baseline_AvgDailyEve3hRamp_MW,Tm.Scenario_AvgDailyEve3hRamp_MW,Tm.Delta_AvgDailyEve3hRamp_MW);
            printRow('Load factor (month)',       Tm.Baseline_LoadFactor_month,    Tm.Scenario_LoadFactor_month,    Tm.Delta_LoadFactor_month);
            fprintf('%s\n', repmat('-',1,80));
        end
    end

    % Append scenario rows to master table
    allRowsMaster = [allRowsMaster; scenRows]; %#ok<AGROW>
end

% ---------- Combined CSV across all scenarios/months/years ----------
stamp = datestr(now,'yyyymmdd_HHMMSS');
allCsv = fullfile(monthlyOutDir, sprintf('%s_monthly_summary_%s.csv', statePrefix, stamp));
if ~isempty(allRowsMaster)
    writetable(allRowsMaster, allCsv);
    fprintf('\n[master] Saved combined monthly summary: %s\n', allCsv);
else
    warning('[master] No rows to save.');
end

%% ================= helper functions =================
function M = safeReadMatrix(pathStr)
% Robust numeric load that discards header automatically. Falls back to detectImportOptions if needed.
    try
        M = readmatrix(pathStr);
        if isempty(M) || size(M,2) < 4
            error('readmatrix returned empty or too few columns');
        end
    catch
        opts = detectImportOptions(pathStr, 'NumHeaderLines', 1, 'Delimiter', ',');
        T = readtable(pathStr, opts);
        M = table2array(T);
    end
end

function [t, v] = wideToLongMatrix(M)
% M columns: [Year, Month, Day, h1 ... h24]
    y = M(:,1); m = M(:,2); d = M(:,3);
    H = M(:,4:27);
    n = size(M,1);
    v  = reshape(H.', [], 1);
    hr = repmat((0:23).', n, 1);
    t  = datetime(repelem(y,24), repelem(m,24), repelem(d,24), hr, 0, 0);
end

function S = dailyAverages(t, D, evStart, evHrs)
% Compute per-day metrics then average across all days of (t,D).
    S = struct();
    if isempty(t)
        fields = {'AvgDailyPeak_MW','AvgDailyEnergy_MWh','AvgDailyMaxRamp_MWph', ...
                  'AvgDailyRampP95_MWph','AvgDailyEve3hRamp_MW','LoadFactor_month'};
        for f = fields, S.(f{1}) = NaN; end
        return
    end

    % Monthly load factor (uses whole month)
    Dm = double(D(:));
    mu = mean(Dm,'omitnan');
    pk = max(Dm,[],'omitnan');
    S.LoadFactor_month = mu / max(pk, eps);

    % Daily groups
    d0 = dateshift(t,'start','day');
    uDays = unique(d0);
    nd = numel(uDays);

    daily_peak   = nan(nd,1);
    daily_energy = nan(nd,1);
    daily_maxr   = nan(nd,1);
    daily_p95r   = nan(nd,1);
    daily_evramp = nan(nd,1);

    for i = 1:nd
        mask = d0 == uDays(i);
        Di   = double(D(mask));
        ti   = t(mask);

        if numel(Di) < 2, continue; end

        % Peak
        daily_peak(i)   = max(Di, [], 'omitnan');

        % Energy (MWh)
        daily_energy(i) = sumNoNa(Di); % dtH=1h

        % Ramps
        r = abs(diff(Di));
        if ~isempty(r)
            daily_maxr(i) = max(r, [], 'omitnan');
            daily_p95r(i) = prctile(r, 95);
        end

        % Evening 3h ramp
        if numel(Di) > evHrs
            ok    = hour(ti) >= evStart & hour(ti) <= (23 - (evHrs - 1));
            ahead = [Di((1+evHrs):end); nan(evHrs,1)];
            delta = ahead - Di;
            delta(~ok) = NaN;
            daily_evramp(i) = max(delta, [], 'omitnan'); % MW over the 3h window
        end
    end

    % Averages across days
    S.AvgDailyPeak_MW        = mean(daily_peak,   'omitnan');
    S.AvgDailyEnergy_MWh     = mean(daily_energy, 'omitnan');
    S.AvgDailyMaxRamp_MWph   = mean(daily_maxr,   'omitnan');
    S.AvgDailyRampP95_MWph   = mean(daily_p95r,   'omitnan');
    S.AvgDailyEve3hRamp_MW   = mean(daily_evramp, 'omitnan');
end

function s = sumNoNa(x)
% Sum that ignores NaNs (replacement for nansum in older MATLAB).
    if isempty(x)
        s = 0;
    else
        x = x(~isnan(x));
        if isempty(x), s = 0; else, s = sum(x); end
    end
end

function printHeader(titleStr)
    fprintf('%s\n', repmat('=',1,80));
    fprintf('%s\n', titleStr);
    fprintf('%s\n', repmat('-',1,80));
    fprintf('%-24s  %-12s  %-12s  %-12s\n', 'Metric', 'Baseline', 'Scenario', 'Delta');
    fprintf('%s\n', repmat('-',1,80));
end

function printRow(lbl, b, r, d)
    fprintf('%-24s  %10.3f    %10.3f    %10.3f\n', lbl, b, r, d);
end

function robustExport(fig, outPath, varargin)
    if isempty(fig) || ~ishandle(fig) || ~isvalid(fig)
        warning('robustExport: invalid figure for %s (skipping).', outPath);
        return
    end
    try
        drawnow; pause(0.05);
        exportgraphics(fig, outPath, varargin{:});
    catch ME
         warning('exportgraphics failed for %s (%s). Falling back to print.', outPath, ME.message);
         try
             set(fig,'Renderer','painters');
             print(fig, outPath, '-dpng','-r200');
         catch ME2
             warning('Fallback print failed for %s: %s', outPath, ME2.message);
         end
    end
end

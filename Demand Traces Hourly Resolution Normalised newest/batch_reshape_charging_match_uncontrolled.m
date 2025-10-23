% %% batch_reshape_charging_from_allEV.m
% % Build CHARGING-ONLY reshaped profiles (no V2G) per state & scenario,
% % using ONLY the raw uncontrolled allEV file as input.
% %
% % Logic:
% %  - Take uncontrolled MW series.
% %  - Extract reference week (hrs 102..269) as 7x24 template (MW).
% %  - Compute daily scale factors for the whole period by mapping days to template days.
% %  - Reshape the 7x24 template per scenario charge-hour heuristics (rank-based, non-negative).
% %  - (Optional) Smooth the template and re-normalise each template day to preserve its daily MWh.
% %  - Rebuild full series with original daily scales -> exact daily & annual energy = uncontrolled.
% %  - Save one CSV per (state, scenario) into the same state folder.
% 
% clc; clear; close all;
% 
% %% SETTINGS
% state_glob   = '*_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_reshapedCharging';
% startHour    = 102;           % 1-based index of ref-week start in the hourly series
% hoursPerDay  = 24;
% weekLen      = 7 * hoursPerDay;
% apply_smoothing = true;       % smooth template days a touch to be “less abrupt”
% smooth_win_hours = 2;         % moving-average window over hours (per day)
% 
% %% FIND STATE FOLDERS
% stateDirs = dir(state_glob);
% if isempty(stateDirs)
%     error('No state folders matching "%s" under %s', state_glob, pwd);
% end
% 
% for s = 1:numel(stateDirs)
%     if ~stateDirs(s).isdir, continue; end
%     statePath = fullfile(stateDirs(s).folder, stateDirs(s).name);
%     [~, stateFolderName] = fileparts(statePath);
%     STATE = extractBefore(stateFolderName, '_RefYear'); % best-effort
%     fprintf('\n========== STATE: %s ==========\n', STATE);
% 
%     % Uncontrolled (allEV) file in this state folder
%     allEV = dir(fullfile(statePath, sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_allEV*.csv', STATE)));
%     if isempty(allEV)
%         warning('No uncontrolled "%s_..._allEV*.csv" in %s. Skipping state.', STATE, statePath);
%         continue;
%     end
%     allEV_path = fullfile(allEV(1).folder, allEV(1).name);
% 
%     % Load uncontrolled (MW) -> hourly vector
%     Tall = read_daily_csv_strict(allEV_path);
%     [t_all, P_unctrl] = daily_to_hourly(Tall);
%     if numel(P_unctrl) < startHour + weekLen - 1
%         warning('State %s: series too short for reference week. Skipping.', STATE);
%         continue;
%     end
% 
%     % ===== Reference week from UNCONTROLLED (MW) =====
%     baseWeekVec = P_unctrl(startHour : startHour + weekLen - 1); % length 168
%     baseWeek    = reshape(baseWeekVec, hoursPerDay, []).';       % 7x24 MW
% 
%     % ===== Map each day in full period to template day & compute daily scales =====
%     dayDates = dateshift(t_all, 'start', 'day');
%     daysUnique = unique(dayDates);
%     numDays = numel(daysUnique);
% 
%     baseStartDay = floor((startHour - 1) / hoursPerDay) + 1;     % 1..7
%     tplIdxPerDay = mod((1:numDays)' - baseStartDay, 7) + 1;      % map each day to 1..7
% 
%     % Split uncontrolled into days x 24
%     P_un_days = reshape(P_unctrl(1:numDays*24), 24, []).';        % numDays x 24
%     dailyScales = zeros(numDays,1);
%     for d = 1:numDays
%         baseDay = baseWeek(tplIdxPerDay(d), :);   % MW template day
%         dailyScales(d) = compute_daily_scale(P_un_days(d,:), baseDay); % ~daily sum ratio
%     end
% 
%     % ===== SCENARIOS to produce (define charge windows) =====
%     scenarioList = scenario_catalog();  % struct of scenarios with .name and .charge_hours
% 
%     % ===== For each scenario, reshape template and rebuild full series =====
%     for i = 1:numel(scenarioList)
%         scen = scenarioList(i);
%         fprintf('  -- Scenario: %s\n', scen.name);
% 
%         % --- Reshape EACH TEMPLATE DAY (charging-only, non-negative), preserve day energy ---
%         scenWeek = zeros(size(baseWeek));          % 7x24 MW
%         for d = 1:7
%             charge_hours = scen.charge_hours(:)';  % vector of hours-of-day in [0..23] (1..24 indexing inside helper)
%             rule.charge_hours = hour0to23_to_colIdx(charge_hours);   % convert to 1..24
%             scenWeek(d,:) = apply_day_rule(baseWeek(d,:), rule);     % rank-based, permutes values -> preserves sum
%         end
% 
%         % Optional smoothing to be less abrupt (then re-normalise each day to original template day energy)
%         if apply_smoothing
%             scenWeek = smooth_template(scenWeek, smooth_win_hours);
%             scenWeek = renormalise_template_to_baseEnergy(scenWeek, baseWeek);
%         end
% 
%         % Final check: template daily & weekly energy preserved vs baseWeek
%         validate_energy_preservation(baseWeek, scenWeek, scen.name);
% 
%         % --- Rebuild full series using original daily scales -> exact daily & annual MWh match ---
%         reshapedDaily = zeros(numDays, hoursPerDay);
%         for d = 1:numDays
%             reshapedDaily(d,:) = scenWeek(tplIdxPerDay(d), :) * dailyScales(d);
%         end
%         P_final = reshape(reshapedDaily.', [], 1);   % hourly MW, length = numDays*24 (aligned to t_all)
% 
%         % (Sanity) Yearly MWh equality with uncontrolled (should match)
%         % If you want, uncomment to assert:
%         % for y = unique(year(t_all)).'
%         %     idxY = year(t_all)==y;
%         %     E_un = sum(P_unctrl(idxY));
%         %     E_rs = sum(P_final(idxY));
%         %     assert(abs(E_un - E_rs) < 1e-6*max(1,E_un), 'Year %d energy mismatch', y);
%         % end
% 
%         % --- Save as daily wide CSV into SAME STATE FOLDER ---
%         outName = sprintf('%s_%s_charging_only_MW_final.csv', STATE, scen.name);
%         outPath = fullfile(statePath, outName);
%         write_hourly_to_daily_csv(t_all(1:numDays*24), P_final, outPath);
%         fprintf('     -> saved %s\n', outName);
%     end
% end
% 
% fprintf('\nAll states/scenarios done.\n');
% 
% %% ===================== Helpers =====================
% 
% function T = read_daily_csv_strict(path)
%     % Read CSV with expected first 27 columns (Year, Month, Day, 1..24)
%     opts = detectImportOptions(path, 'NumHeaderLines', 0);
%     T = readtable(path, opts);
%     % If there is a junk 2nd row, remove it (your data often has one)
%     if height(T) >= 2 && any(contains(string(T{2,:}), "Var"))
%         T(2,:) = [];
%     end
%     % Enforce names
%     if width(T) < 27
%         error('File %s must have at least 27 columns (Year,Month,Day,1..24).', path);
%     end
%     T.Properties.VariableNames(1:27) = [{'Year','Month','Day'}, arrayfun(@num2str, 1:24, 'UniformOutput', false)];
% 
%     % Ensure numeric hours
%     for k = 4:27
%         if ~isnumeric(T{:,k})
%             T{:,k} = str2double(string(T{:,k}));
%         end
%     end
% end
% 
% function [t, y] = daily_to_hourly(T)
%     Y=T.Year; M=T.Month; D=T.Day;
%     nDays=height(T); t=NaT(nDays*24,1); y=zeros(nDays*24,1);
%     p=1;
%     for i=1:nDays
%         base=datetime(Y(i),M(i),D(i),0,0,0);
%         h=(0:23)'; ti=base+hours(h); vi=T{i,4:27}.';
%         t(p:p+23)=ti; y(p:p+23)=vi; p=p+24;
%     end
%     bad=isnat(t)|isnan(y); t(bad)=[]; y(bad)=[]; % drop any NaNs if present
% end
% 
% function idx = hour0to23_to_colIdx(h0)
%     % Convert hours 0..23 to 1..24 column indices
%     idx = h0 + 1;
%     idx = idx(idx>=1 & idx<=24);
% end
% 
% function scale = compute_daily_scale(actualDay, baseDay)
%     % Match day energy: actualDay ≈ scale * baseDay  => scale = sum(actualDay)/sum(baseDay)
%     baseE = sum(baseDay);
%     if baseE <= 0
%         scale = 0;
%     else
%         scale = sum(actualDay) / baseE;
%     end
% end
% 
% function reshapedDay = apply_day_rule(dayValues, rule)
%     % Charging-only reshaper, rank-based:
%     % Put larger values into charge_hours, smaller into other hours.
%     % This is a permutation of the 24 values -> preserves daily sum & non-negativity.
%     H = 1:numel(dayValues);
%     if isfield(rule,'charge_hours'), ch = unique(rule.charge_hours);
%     else, ch = []; end
%     other = setdiff(H, ch, 'stable');
% 
%     [~, desc] = sort(dayValues, 'descend');  % big values
%     reshapedDay = zeros(size(dayValues));
%     used = false(size(dayValues));
% 
%     % Fill charge hours with largest remaining values
%     for k=1:numel(ch)
%         src = desc(find(~used(desc),1,'first'));
%         reshapedDay(ch(k)) = dayValues(src); used(src)=true;
%     end
% 
%     % Fill remainder preserving order of leftover values
%     left = H(~used);
%     reshapedDay(other) = dayValues(left);
% 
%     reshapedDay = max(reshapedDay, 0); % safety
% end
% 
% function W = smooth_template(W, win)
%     % Moving-average per day (hour axis); keep non-negativity.
%     if nargin<2, win=2; end
%     for d=1:size(W,1)
%         v = W(d,:);
%         v = movmean(v, max(1,win), 'Endpoints','shrink');
%         W(d,:) = max(v,0);
%     end
% end
% 
% function Wn = renormalise_template_to_baseEnergy(W, baseW)
%     % Re-normalise each template day to the base template day energy (preserve day MWh)
%     Wn = W;
%     for d=1:size(W,1)
%         Ebase = sum(baseW(d,:));
%         Enew  = sum(W(d,:));
%         if Enew > 0
%             Wn(d,:) = W(d,:) * (Ebase / Enew);
%         else
%             Wn(d,:) = baseW(d,:);
%         end
%     end
% end
% 
% function validate_energy_preservation(baseWeek, scenarioWeek, scenId)
%     % Ensure the reshaped template preserves daily & weekly energy of baseWeek
%     baselineDaily = sum(baseWeek, 2);
%     scenarioDaily = sum(scenarioWeek, 2);
%     tol = max(1e-9, 1e-9 * max(abs(baselineDaily)));
%     if any(abs(scenarioDaily - baselineDaily) > tol)
%         error('Template daily energy mismatch for scenario %s.', scenId);
%     end
%     if abs(sum(scenarioDaily)-sum(baselineDaily)) > tol*7
%         error('Template weekly energy mismatch for scenario %s.', scenId);
%     end
% end
% 
% function write_hourly_to_daily_csv(t, yMW, outPath)
%     % Write hourly series into daily wide CSV with header Year,Month,Day,1..24
%     Y=year(t); M=month(t); D=day(t); H=hour(t);
%     T=table(Y,M,D,H,yMW,'VariableNames',{'Year','Month','Day','Hour','MW'});
%     days=unique(T(:,1:3),'rows');
%     out=[days, array2table(nan(height(days),24), 'VariableNames', arrayfun(@num2str,1:24,'UniformOutput',false))];
%     for i=1:height(days)
%         idx=T.Year==days.Year(i) & T.Month==days.Month(i) & T.Day==days.Day(i);
%         hv=T.Hour(idx); mv=T.MW(idx);
%         for h=0:23
%             j=find(hv==h,1,'first');
%             if ~isempty(j), out{i,3+h+1}=mv(j); end
%         end
%     end
%     writetable(out, outPath);
% end
% 
% function S = scenario_catalog()
%     % Define your charging-only scenarios via charge windows (0..23).
%     % Add/adjust to match your smart-charging heuristics.
%     k=0; S = struct('name',{},'charge_hours',{});
%     add('2p1_solar_soak'            , 10:16);
%     add('2p2_peak_clipping'         , [1:4 11:15]);
%     add('2p3_pv_firming_ramp'       , 10:16);
%     add('2p4_workplace_day'         , 9:16);
%     add('2p5_night_valley'          , 0:5);
%     add('2p6_near_optimal_flatten'  , 8:16);
%     function add(nm, hrs)
%         k=k+1; S(k).name = nm; S(k).charge_hours = hrs;
%     end
% end


%% redoing only for SA and VIC because it crashed before running all

%% batch_reshape_charging_from_allEV.m
% Build CHARGING-ONLY reshaped profiles (no V2G) per state & scenario,
% using ONLY the raw uncontrolled allEV file as input.
%
% Now restricted to state folders: SA and VIC.
%
% Logic:
%  - Take uncontrolled MW series.
%  - Extract reference week (hrs 102..269) as 7x24 template (MW).
%  - Compute daily scale factors for the whole period by mapping days to template days.
%  - Reshape the 7x24 template per scenario charge-hour heuristics (rank-based, non-negative).
%  - (Optional) Smooth the template and re-normalise each template day to preserve its daily MWh.
%  - Rebuild full series with original daily scales -> exact daily & annual energy = uncontrolled.
%  - Save one CSV per (state, scenario) into the same state folder.

clc; clear; close all;

%% SETTINGS
state_glob   = '*_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_reshapedCharging';
startHour    = 102;           % 1-based index of ref-week start in the hourly series
hoursPerDay  = 24;
weekLen      = 7 * hoursPerDay;
apply_smoothing   = true;     % smooth template days a touch to be “less abrupt”
smooth_win_hours  = 2;        % moving-average window over hours (per day)

% Only run for these states:
allowedStates = ["VIC"];

%% FIND STATE FOLDERS
stateDirs = dir(state_glob);
if isempty(stateDirs)
    error('No state folders matching "%s" under %s', state_glob, pwd);
end

for s = 1:numel(stateDirs)
    if ~stateDirs(s).isdir, continue; end
    statePath = fullfile(stateDirs(s).folder, stateDirs(s).name);
    [~, stateFolderName] = fileparts(statePath);
    STATE = extractBefore(stateFolderName, '_RefYear'); % best-effort

    % --- Restrict to SA and VIC only ---
    if isempty(STATE) || ~any(strcmpi(STATE, allowedStates))
        fprintf('Skipping folder "%s" (STATE="%s" not in %s).\n', stateFolderName, STATE, strjoin(allowedStates, ', '));
        continue;
    end

    fprintf('\n========== STATE: %s ==========\n', STATE);

    % Uncontrolled (allEV) file in this state folder
    allEV = dir(fullfile(statePath, sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_allEV*.csv', STATE)));
    if isempty(allEV)
        warning('No uncontrolled "%s_..._allEV*.csv" in %s. Skipping state.', STATE, statePath);
        continue;
    end
    allEV_path = fullfile(allEV(1).folder, allEV(1).name);

    % Load uncontrolled (MW) -> hourly vector
    Tall = read_daily_csv_strict(allEV_path);
    [t_all, P_unctrl] = daily_to_hourly(Tall);
    if numel(P_unctrl) < startHour + weekLen - 1
        warning('State %s: series too short for reference week. Skipping.', STATE);
        continue;
    end

    % ===== Reference week from UNCONTROLLED (MW) =====
    baseWeekVec = P_unctrl(startHour : startHour + weekLen - 1); % length 168
    baseWeek    = reshape(baseWeekVec, hoursPerDay, []).';       % 7x24 MW

    % ===== Map each day in full period to template day & compute daily scales =====
    dayDates  = dateshift(t_all, 'start', 'day');
    daysUnique = unique(dayDates);
    numDays   = numel(daysUnique);

    baseStartDay = floor((startHour - 1) / hoursPerDay) + 1;     % 1..7
    tplIdxPerDay = mod((1:numDays)' - baseStartDay, 7) + 1;      % map each day to 1..7

    % Split uncontrolled into days x 24
    P_un_days   = reshape(P_unctrl(1:numDays*24), 24, []).';     % numDays x 24
    dailyScales = zeros(numDays,1);
    for d = 1:numDays
        baseDay = baseWeek(tplIdxPerDay(d), :);                  % MW template day
        dailyScales(d) = compute_daily_scale(P_un_days(d,:), baseDay); % ~daily sum ratio
    end

    % ===== SCENARIOS to produce (define charge windows) =====
    scenarioList = scenario_catalog();  % struct of scenarios with .name and .charge_hours

    % ===== For each scenario, reshape template and rebuild full series =====
    for i = 1:numel(scenarioList)
        scen = scenarioList(i);
        fprintf('  -- Scenario: %s\n', scen.name);

        % --- Reshape EACH TEMPLATE DAY (charging-only, non-negative), preserve day energy ---
        scenWeek = zeros(size(baseWeek));          % 7x24 MW
        for d = 1:7
            charge_hours = scen.charge_hours(:)';  % vector of hours-of-day in [0..23] (1..24 indexing inside helper)
            rule.charge_hours = hour0to23_to_colIdx(charge_hours);   % convert to 1..24
            scenWeek(d,:) = apply_day_rule(baseWeek(d,:), rule);     % rank-based, permutes values -> preserves sum
        end

        % Optional smoothing to be less abrupt (then re-normalise each day to original template day energy)
        if apply_smoothing
            scenWeek = smooth_template(scenWeek, smooth_win_hours);
            scenWeek = renormalise_template_to_baseEnergy(scenWeek, baseWeek);
        end

        % Final check: template daily & weekly energy preserved vs baseWeek
        validate_energy_preservation(baseWeek, scenWeek, scen.name);

        % --- Rebuild full series using original daily scales -> exact daily & annual MWh match ---
        reshapedDaily = zeros(numDays, hoursPerDay);
        for d = 1:numDays
            reshapedDaily(d,:) = scenWeek(tplIdxPerDay(d), :) * dailyScales(d);
        end
        P_final = reshape(reshapedDaily.', [], 1);   % hourly MW, length = numDays*24 (aligned to t_all)

        % --- Save as daily wide CSV into SAME STATE FOLDER ---
        outName = sprintf('%s_%s_charging_only_MW_final.csv', STATE, scen.name);
        outPath = fullfile(statePath, outName);
        write_hourly_to_daily_csv(t_all(1:numDays*24), P_final, outPath);
        fprintf('     -> saved %s\n', outName);
    end
end

fprintf('\nSA & VIC scenarios done.\n');

%% ===================== Helpers =====================

function T = read_daily_csv_strict(path)
    % Read CSV with expected first 27 columns (Year, Month, Day, 1..24)
    opts = detectImportOptions(path, 'NumHeaderLines', 0);
    T = readtable(path, opts);
    % If there is a junk 2nd row, remove it (common in your data)
    if height(T) >= 2 && any(contains(string(T{2,:}), "Var"))
        T(2,:) = [];
    end
    % Enforce names
    if width(T) < 27
        error('File %s must have at least 27 columns (Year,Month,Day,1..24).', path);
    end
    T.Properties.VariableNames(1:27) = [{'Year','Month','Day'}, arrayfun(@num2str, 1:24, 'UniformOutput', false)];

    % Ensure numeric hours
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
    bad=isnat(t)|isnan(y); t(bad)=[]; y(bad)=[]; % drop any NaNs if present
end

function idx = hour0to23_to_colIdx(h0)
    % Convert hours 0..23 to 1..24 column indices
    idx = h0 + 1;
    idx = idx(idx>=1 & idx<=24);
end

function scale = compute_daily_scale(actualDay, baseDay)
    % Match day energy: actualDay ≈ scale * baseDay  => scale = sum(actualDay)/sum(baseDay)
    baseE = sum(baseDay);
    if baseE <= 0
        scale = 0;
    else
        scale = sum(actualDay) / baseE;
    end
end

function reshapedDay = apply_day_rule(dayValues, rule)
    % Charging-only reshaper, rank-based:
    % Put larger values into charge_hours, smaller into other hours.
    % This is a permutation of the 24 values -> preserves daily sum & non-negativity.
    H = 1:numel(dayValues);
    if isfield(rule,'charge_hours'), ch = unique(rule.charge_hours);
    else, ch = []; end
    other = setdiff(H, ch, 'stable');

    [~, desc] = sort(dayValues, 'descend');  % big values
    reshapedDay = zeros(size(dayValues));
    used = false(size(dayValues));

    % Fill charge hours with largest remaining values
    for k=1:numel(ch)
        src = desc(find(~used(desc),1,'first'));
        reshapedDay(ch(k)) = dayValues(src); used(src)=true;
    end

    % Fill remainder preserving order of leftover values
    left = H(~used);
    reshapedDay(other) = dayValues(left);

    reshapedDay = max(reshapedDay, 0); % safety
end

function W = smooth_template(W, win)
    % Moving-average per day (hour axis); keep non-negativity.
    if nargin<2, win=2; end
    for d=1:size(W,1)
        v = W(d,:);
        v = movmean(v, max(1,win), 'Endpoints','shrink');
        W(d,:) = max(v,0);
    end
end

function Wn = renormalise_template_to_baseEnergy(W, baseW)
    % Re-normalise each template day to the base template day energy (preserve day MWh)
    Wn = W;
    for d=1:size(W,1)
        Ebase = sum(baseW(d,:));
        Enew  = sum(W(d,:));
        if Enew > 0
            Wn(d,:) = W(d,:) * (Ebase / Enew);
        else
            Wn(d,:) = baseW(d,:);
        end
    end
end

function validate_energy_preservation(baseWeek, scenarioWeek, scenId)
    % Ensure the reshaped template preserves daily & weekly energy of baseWeek
    baselineDaily = sum(baseWeek, 2);
    scenarioDaily = sum(scenarioWeek, 2);
    tol = max(1e-9, 1e-9 * max(abs(baselineDaily)));
    if any(abs(scenarioDaily - baselineDaily) > tol)
        error('Template daily energy mismatch for scenario %s.', scenId);
    end
    if abs(sum(scenarioDaily)-sum(baselineDaily)) > tol*7
        error('Template weekly energy mismatch for scenario %s.', scenId);
    end
end

function write_hourly_to_daily_csv(t, yMW, outPath)
    % Write hourly series into daily wide CSV with header Year,Month,Day,1..24
    Y=year(t); M=month(t); D=day(t); H=hour(t);
    T=table(Y,M,D,H,yMW,'VariableNames',{'Year','Month','Day','Hour','MW'});
    days=unique(T(:,1:3),'rows');
    out=[days, array2table(nan(height(days),24), 'VariableNames', arrayfun(@num2str,1:24,'UniformOutput',false))];
    for i=1:height(days)
        idx=T.Year==days.Year(i) & T.Month==days.Month(i) & T.Day==days.Day(i);
        hv=T.Hour(idx); mv=T.MW(idx);
        for h=0:23
            j=find(hv==h,1,'first');
            if ~isempty(j), out{i,3+h+1}=mv(j); end
        end
    end
    writetable(out, outPath);
end

function S = scenario_catalog()
    % Define charging-only scenarios via charge windows (0..23).
    k=0; S = struct('name',{},'charge_hours',{});
    add('2p1_solar_soak'            , 10:16);
    add('2p2_peak_clipping'         , [1:4 11:15]);
    add('2p3_pv_firming_ramp'       , 10:16);
    add('2p4_workplace_day'         , 9:16);
    add('2p5_night_valley'          , 0:5);
    add('2p6_near_optimal_flatten'  , 8:16);
    function add(nm, hrs)
        k=k+1; S(k).name = nm; S(k).charge_hours = hrs;
    end
end

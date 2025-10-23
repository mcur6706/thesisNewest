++% % batch_make_partial_v2g_all_states.m
% Walk state -> scenario -> availability folders and build Composite (Vmob+Vflex).
% Logic unchanged:
%  - Vmob scaled so annual MWh = 70% of uncontrolled (per year)
%  - Vflex = complement of smart-charging window, weekly zero-mean,
%    weekly shift <= 30% of uncontrolled weekly MWh (no power cap here)
%  - Save final CSV and July-first-week plots (2024/2040/2050)
% 
% clc; clear; close all;
% 
% % === USER OPTIONS ===
% years_to_plot = [2024 2040 2050];
% target_month  = 7;         % July
% f_shift       = 0.30;      % 30% weekly energy shift budget
% dtH           = 1;         % hours
% state_glob    = '*_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_partial_v2g';

% % === FIND STATE FOLDERS ===
% stateDirs = dir(state_glob);
% if isempty(stateDirs)
%     error('No state folders matching "%s" in %s', state_glob, pwd);
% end
% 
% for s = 1:numel(stateDirs)
%     if ~stateDirs(s).isdir, continue; end
%     statePath = fullfile(stateDirs(s).folder, stateDirs(s).name);
%     [~, stateFolderName] = fileparts(statePath);
%     STATE = extractBefore(stateFolderName, '_RefYear'); % best-effort
% 
%     fprintf('\n========== STATE: %s ==========\n', STATE);
% 
%     Uncontrolled (allEV) CSV in the state folder
%     allEVList = dir(fullfile(statePath, '*_RefYear_2023_STEP_CHANGE_POE10_allEV.csv'));
%     if isempty(allEVList)
%         warning('No "*_allEV.csv" found in %s. Skipping state.', statePath);
%         continue;
%     end
%     file_allEV = fullfile(allEVList(1).folder, allEVList(1).name);
% 
%     % Scenario subfolders (3p1_..., 3p2_..., etc.)
%     scenDirs = dir(fullfile(statePath, '3p*'));
%     if isempty(scenDirs)
%         warning('No scenario subfolders "3p*" in %s', statePath);
%         continue;
%     end
% 
%     for d = 1:numel(scenDirs)
%         if ~scenDirs(d).isdir, continue; end
%         scenPath = fullfile(scenDirs(d).folder, scenDirs(d).name);
%         scenName = scenDirs(d).name;  % e.g. 3p1_solar_soak_evening_v2g
%         fprintf('  -- Scenario: %s\n', scenName);
% 
%         Find Vmob (has 'mobility' in filename)
%         vmobList = dir(fullfile(scenPath, '*mobility*.csv'));
%         if isempty(vmobList)
%             warning('    No mobility file in %s (looking for *mobility*.csv). Skipping scenario.', scenPath);
%             continue;
%         end
%         file_Vmob = fullfile(vmobList(1).folder, vmobList(1).name);
% 
%         Find ALL Vflex (availability variants): '*Vflex*scaled_*.csv'
%         vflexList = dir(fullfile(scenPath, '*Vflex*scaled_*.csv'));
%         if isempty(vflexList)
%             warning('    No Vflex scaled files in %s (looking for *Vflex*scaled_*.csv).', scenPath);
%             fallback: any Vflex
%             vflexList = dir(fullfile(scenPath, '*Vflex*.csv'));
%         end
% 
%         Load uncontrolled + mobility once (shared across all availabilities)
%         TT_all  = to_hourly_tt(clean_csv(file_allEV,  true,  true),  'MW');   % MW
%         TT_mob  = to_hourly_tt(clean_csv(file_Vmob,   true,  true),  'x');    % normalised
% 
%         Heuristic charge_hours from scenario name
%         charge_hours_all = scenario_charge_hours_from_name(scenName);
% 
%         Align TT_mob to TT_all (intersection), then RECOMPUTE hours & preference here
%         [TT_all, TT_mob] = align_intersection(TT_all, TT_mob);
%         t_all = TT_all.Time; y_all = TT_all.MW; x_mob = TT_mob.x;
%         Y  = year(t_all); M = month(t_all); D = day(t_all); Hr = hour(t_all);
%         wk = week(t_all,'weekofyear');
% 
%         >>> FIX: rebuild preference on the aligned timestamps <<<
%         is_charge_hr = ismember(Hr, charge_hours_all);
%         u_pref = ones(size(Hr)); u_pref(~is_charge_hr) = -1;
% 
%         Scale Vmob per year to 70% uncontrolled annual MWh
%         P_mob = zeros(size(y_all));
%         for y = unique(Y).'
%             idxY = (Y==y);
%             E_unctrl_y  = sum(y_all(idxY)) * dtH;
%             Emob_raw_y  = sum(x_mob(idxY)) * dtH;
%             if Emob_raw_y <= 0
%                 error('    Vmob raw annual energy is zero/negative for %s %s %d.', STATE, scenName, y);
%             end
%             s07 = (0.7 * E_unctrl_y) / Emob_raw_y;
%             P_mob(idxY) = s07 * x_mob(idxY);
%         end
% 
%         Create plot folder now
%         plotDir = fullfile(scenPath, 'plot_comparison');
%         if ~exist(plotDir, 'dir'), mkdir(plotDir); end
% 
%         Process each availability-specific Vflex
%         for k = 1:numel(vflexList)
%             file_Vflex = fullfile(vflexList(k).folder, vflexList(k).name);
% 
%             Extract availability tag (e.g., "100" in "...scaled_100.csv")
%             avail = regexp(vflexList(k).name, 'scaled_(\d+)', 'tokens', 'once');
%             if isempty(avail), availStr = 'NA'; else, availStr = avail{1}; end
% 
%             fprintf('      availability=%s from %s\n', availStr, vflexList(k).name);
% 
%             Load & align Vflex to uncontrolled axis (and P_mob)
%             TT_flex = to_hourly_tt(clean_csv(file_Vflex, false, true), 'v');
%             [TT_allA, TT_flexA] = align_intersection(TT_all, TT_flex);
%             [TT_allA, TT_mobA]  = align_intersection(TT_allA, timetable(TT_all.Time, P_mob, 'VariableNames', {'mob'}));
% 
%             tA = TT_allA.Time; y_allA = TT_allA.MW; P_mobA = TT_mobA.mob; v_flex = TT_flexA.v;
%             YA = year(tA); MA = month(tA); DA = day(tA); HrA = hour(tA); wkA = week(tA,'weekofyear');
% 
%             Preference on aligned timestamps for this availability
%             is_charge_hrA = ismember(HrA, charge_hours_all);
%             u_prefA = ones(size(HrA)); u_prefA(~is_charge_hrA) = -1;
% 
%             Build P_flex with weekly neutrality and shift<=30% weekly uncontrolled
%             P_flex = zeros(size(y_allA));
%             for yy = unique(YA).'
%                 idxY = (YA==yy);
%                 for w = unique(wkA(idxY)).'
%                     idxYW = idxY & (wkA==w);
%                     if ~any(idxYW), continue; end
% 
%                     E_unctrl_w = sum(y_allA(idxYW)) * dtH;
% 
%                     u = u_prefA(idxYW) .* max(0, min(1, v_flex(idxYW))); % sign by pref, mag by vflex
%                     u = u - mean(u);                                     % weekly zero-mean
% 
%                     umax = max(abs(u));
%                     if umax < 1e-9
%                         P_flex(idxYW) = 0; continue;
%                     end
%                     u = u / umax;
% 
%                     S = sum(abs(u));
%                     lambda = (S<1e-12) * 0 + (S>=1e-12) * (2*f_shift*E_unctrl_w/dtH) / S;
%                     Pf = lambda * u;
% 
%                     Ebias = sum(Pf)*dtH;                 % neutrality correction
%                     if abs(Ebias) > 1e-9
%                         Pf = Pf - (Ebias/(numel(Pf)*dtH));
%                     end
%                     P_flex(idxYW) = Pf;
%                 end
%             end
% 
%             Compose final
%             P_total = P_mobA + P_flex;
% 
%             === WRITE composite daily CSV into scenario folder ===
%             outCsv = fullfile(scenPath, sprintf('%s_%s_controlled_demand_MW_final_%s.csv', ...
%                 STATE, scenName, availStr));
%             write_hourly_to_daily_csv(tA, P_total, outCsv);
% 
%             === PLOTS: first week of July for 2024, 2040, 2050 ===
%             for yy = years_to_plot
%                 idxJul = (year(tA)==yy) & (month(tA)==target_month);
%                 if ~any(idxJul), continue; end
%                 days_jul = unique(day(tA(idxJul)));
%                 if isempty(days_jul), continue; end
%                 first7 = days_jul(1:min(7, numel(days_jul)));
%                 idxW = (year(tA)==yy) & (month(tA)==target_month) & ismember(day(tA), first7);
% 
%                 fig = figure('Color','w','Visible','off');
%                 plot(tA(idxW), y_allA(idxW), 'LineWidth', 1.6); hold on;
%                 plot(tA(idxW), P_total(idxW), 'LineWidth', 1.6);
%                 grid on; box on;
%                 xlabel('Time'); ylabel('MW');
%                 title(sprintf('%s %s | July first week %d | avail=%s', STATE, scenName, yy, availStr), 'Interpreter','none');
%                 legend('Uncontrolled', 'Composite (Vmob+Vflex)', 'Location', 'best');
% 
%                 pngPath = fullfile(plotDir, sprintf('%s_%s_avail%s_JulyWeek_%d.png', ...
%                     STATE, scenName, availStr, yy));
%                 saveas(fig, pngPath);
%                 close(fig);
%             end
%         end
%     end
% end
% 
% fprintf('\nAll done.\n');
% 
% % ===================== Helpers =====================
% 
% function T = clean_csv(filename, delete_second_row, replace_header)
%     opts = detectImportOptions(filename, 'NumHeaderLines', 0);
%     T = readtable(filename, opts);
%     if delete_second_row && height(T) >= 2, T(2,:) = []; end
%     if replace_header
%         ncols = width(T);
%         if ncols < 27, error('File %s has %d columns; need at least 27.', filename, ncols); end
%         newNames = [{'Year','Month','Day'}, arrayfun(@num2str, 1:24, 'UniformOutput', false)];
%         T.Properties.VariableNames(1:27) = newNames;
%     end
%     for k = 4:27
%         if ~isnumeric(T{:,k}), T{:,k} = str2double(string(T{:,k})); end
%     end
% end
% 
% function TT = to_hourly_tt(T, colname)
%     Y=T.Year; M=T.Month; D=T.Day; nDays=height(T);
%     t=NaT(nDays*24,1); y=zeros(nDays*24,1); p=1;
%     for i=1:nDays
%         base=datetime(Y(i),M(i),D(i),0,0,0);
%         h=(0:23)'; ti=base+hours(h); vi=T{i,4:27}.';
%         t(p:p+23)=ti; y(p:p+23)=vi; p=p+24;
%     end
%     TT=timetable(t,y,'VariableNames',{colname}); TT=sortrows(TT);
%     bad=isnat(TT.t)|isnan(TT.(colname)); if any(bad), TT(bad,:)=[]; end
%     TT.Properties.DimensionNames={'Time','Vars'};
% end
% 
% function [TTa, TTb] = align_intersection(TTa, TTb)
%     t_common = intersect(TTa.Time, TTb.Time);
%     TTa = sortrows(TTa(ismember(TTa.Time, t_common), :));
%     TTb = sortrows(TTb(ismember(TTb.Time, t_common), :));
% end
% 
% function write_hourly_to_daily_csv(t, yMW, outPath)
%     Y=year(t); M=month(t); D=day(t); H=hour(t);
%     T=table(Y,M,D,H,yMW,'VariableNames',{'Year','Month','Day','Hour','MW'});
%     days=unique(T(:,1:3));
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
% function hours = scenario_charge_hours_from_name(scenFolderName)
%     s = lower(scenFolderName);
%     if contains(s,'solar_soak_evening_v2g')           % 3p1
%         hours = 10:16;
%     elseif contains(s,'peak_clipping')                % 3p2
%         hours = [1:4 11:15];
%     elseif contains(s,'pv_firming_ramp')              % 3p3
%         hours = 10:16;
%     elseif contains(s,'workplace_day_evening_discharge') % 3p4
%         hours = 9:16;
%     elseif contains(s,'night_valley_morning_discharge')  % 3p5
%         hours = 0:5;
%     elseif contains(s,'near_optimal_flattening')         % 3p6
%         hours = 8:16;
%     else
%         hours = 10:16; % fallback
%     end
% end

%% batch_make_partial_v2g_VIC_3p2to3p6.m
% VIC only; scenarios 3p2..3p6 only.
% Builds Composite (Vmob + Vflex) and saves CSV + July-first-week plots.

clc; clear; close all;

%% === USER OPTIONS ===
years_to_plot = [2024 2040 2050];
target_month  = 7;         % July
f_shift       = 0.30;      % 30% weekly energy shift budget
dtH           = 1;         % hours

% Restrict to VIC only:
state_glob = 'VIC_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_partial_v2g';

%% === FIND VIC STATE FOLDER ===
stateDirs = dir(state_glob);
if isempty(stateDirs)
    error('No state folder matching "%s" in %s', state_glob, pwd);
end

statePath = fullfile(stateDirs(1).folder, stateDirs(1).name);
[~, stateFolderName] = fileparts(statePath);
STATE = extractBefore(stateFolderName, '_RefYear'); % "VIC"
fprintf('\n========== STATE: %s ==========\n', STATE);

% Uncontrolled (allEV) CSV expected within the VIC state folder
allEVList = dir(fullfile(statePath, '*_RefYear_2023_STEP_CHANGE_POE10_allEV.csv'));
if isempty(allEVList)
    error('No "*_allEV.csv" found in %s.', statePath);
end
file_allEV = fullfile(allEVList(1).folder, allEVList(1).name);

%% Scenario subfolders (filter to EXACTLY 3p2..3p6 only)
allScenDirs = dir(fullfile(statePath, '3p*'));
if isempty(allScenDirs)
    error('No scenario subfolders "3p*" in %s', statePath);
end
keep = false(size(allScenDirs));
for i = 1:numel(allScenDirs)
    if ~allScenDirs(i).isdir, continue; end
    nm = allScenDirs(i).name;
    if ~isempty(regexp(nm, '^3p[2-6]_', 'once'))   % exactly 3p2_, 3p3_, 3p4_, 3p5_, 3p6_
        keep(i) = true;
    end
end
scenDirs = allScenDirs(keep);
if isempty(scenDirs)
    warning('No scenarios 3p2..3p6 found in %s. Nothing to do.', statePath);
end

%% Load uncontrolled once (MW)
TT_all = to_hourly_tt(clean_csv(file_allEV, true, true), 'MW');   % uncontrolled (MW)

for d = 1:numel(scenDirs)
    if ~scenDirs(d).isdir, continue; end
    scenPath = fullfile(scenDirs(d).folder, scenDirs(d).name);
    scenName = scenDirs(d).name;  % e.g. 3p2_peak_clipping_...
    fprintf('  -- Scenario: %s\n', scenName);

    % Find Vmob (has 'mobility' in filename)
    vmobList = dir(fullfile(scenPath, '*mobility*.csv'));
    if isempty(vmobList)
        warning('    No mobility file in %s (looking for *mobility*.csv). Skipping scenario.', scenPath);
        continue;
    end
    file_Vmob = fullfile(vmobList(1).folder, vmobList(1).name);

    % Find ALL Vflex (availability variants): '*Vflex*scaled_*.csv' (fallback to any Vflex)
    vflexList = dir(fullfile(scenPath, '*Vflex*scaled_*.csv'));
    if isempty(vflexList)
        warning('    No Vflex scaled files in %s (looking for *Vflex*scaled_*.csv). Trying any Vflex...', scenPath);
        vflexList = dir(fullfile(scenPath, '*Vflex*.csv'));
    end
    if isempty(vflexList)
        warning('    No Vflex files in %s. Skipping scenario.', scenPath);
        continue;
    end

    % Load mobility (normalised), derive preferred charge hours from scenario
    TT_mob = to_hourly_tt(clean_csv(file_Vmob, true, true), 'x');  % normalised
    charge_hours_all = scenario_charge_hours_from_name(scenName);

    % Align TT_mob to TT_all (intersection) & build preference on aligned stamps
    [TT_allA, TT_mobA0] = align_intersection(TT_all, TT_mob);
    t_all = TT_allA.Time; y_all = TT_allA.MW; x_mob = TT_mobA0.x;
    Y  = year(t_all); Hr = hour(t_all);
    wk = week(t_all, 'weekofyear');

    is_charge_hr = ismember(Hr, charge_hours_all);
    u_pref = ones(size(Hr)); u_pref(~is_charge_hr) = -1;

    % Scale Vmob per year to 70% uncontrolled annual MWh
    P_mob = zeros(size(y_all));
    for yy = unique(Y).'
        idxY = (Y==yy);
        E_unctrl_y  = sum(y_all(idxY)) * dtH;
        Emob_raw_y  = sum(x_mob(idxY)) * dtH;
        if Emob_raw_y <= 0
            error('    Vmob raw annual energy is zero/negative for %s %s %d.', STATE, scenName, yy);
        end
        s07 = (0.7 * E_unctrl_y) / Emob_raw_y;
        P_mob(idxY) = s07 * x_mob(idxY);
    end

    % Create plot folder now
    plotDir = fullfile(scenPath, 'plot_comparison');
    if ~exist(plotDir, 'dir'), mkdir(plotDir); end

    % Process each availability-specific Vflex
    for k = 1:numel(vflexList)
        file_Vflex = fullfile(vflexList(k).folder, vflexList(k).name);

        % Extract availability tag (e.g., "100" in "...scaled_100.csv")
        avail = regexp(vflexList(k).name, 'scaled_(\d+)', 'tokens', 'once');
        if isempty(avail), availStr = 'NA'; else, availStr = avail{1}; end
        fprintf('      availability=%s from %s\n', availStr, vflexList(k).name);

        % Load & align Vflex to uncontrolled axis (and P_mob)
        TT_flex = to_hourly_tt(clean_csv(file_Vflex, true, true), 'v');
        [TT_allB, TT_flexB] = align_intersection(TT_allA, TT_flex);
        [TT_allB, TT_mobB]  = align_intersection(TT_allB, timetable(TT_allA.Time, P_mob, 'VariableNames', {'mob'}));

        tB = TT_allB.Time; y_allB = TT_allB.MW; P_mobB = TT_mobB.mob; v_flex = TT_flexB.v;
        YB = year(tB); HrB = hour(tB); wkB = week(tB, 'weekofyear');

        % Preference on aligned timestamps for this availability
        is_charge_hrB = ismember(HrB, charge_hours_all);
        u_prefB = ones(size(HrB)); u_prefB(~is_charge_hrB) = -1;

        % Build P_flex with weekly neutrality and shift<=30% weekly uncontrolled
        P_flex = zeros(size(y_allB));
        for yy = unique(YB).'
            idxY = (YB==yy);
            for w = unique(wkB(idxY)).'
                idxYW = idxY & (wkB==w);
                if ~any(idxYW), continue; end

                E_unctrl_w = sum(y_allB(idxYW)) * dtH;

                u = u_prefB(idxYW) .* max(0, min(1, v_flex(idxYW))); % sign by pref, mag by vflex
                u = u - mean(u);                                     % weekly zero-mean

                umax = max(abs(u));
                if umax < 1e-9
                    P_flex(idxYW) = 0;
                    continue;
                end
                u = u / umax;

                S = sum(abs(u));
                if S < 1e-12
                    Pf = zeros(nnz(idxYW),1);
                else
                    lambda = (2*f_shift*E_unctrl_w/dtH) / S;
                    Pf = lambda * u;
                end

                Ebias = sum(Pf)*dtH;                 % neutrality correction
                if abs(Ebias) > 1e-9
                    Pf = Pf - (Ebias/(numel(Pf)*dtH));
                end
                P_flex(idxYW) = Pf;
            end
        end

        % Compose final
        P_total = P_mobB + P_flex;

        % === WRITE composite daily CSV into scenario folder ===
        outCsv = fullfile(scenPath, sprintf('%s_%s_controlled_demand_MW_final_%s.csv', ...
            STATE, scenName, availStr));
        write_hourly_to_daily_csv(tB, P_total, outCsv);

        % === PLOTS: first week of July for 2024, 2040, 2050 ===
        for yy = years_to_plot
            idxJul = (year(tB)==yy) & (month(tB)==target_month);
            if ~any(idxJul), continue; end
            days_jul = unique(day(tB(idxJul)));
            if isempty(days_jul), continue; end
            first7 = days_jul(1:min(7, numel(days_jul)));
            idxW = (year(tB)==yy) & (month(tB)==target_month) & ismember(day(tB), first7);

            fig = figure('Color','w','Visible','off');
            plot(tB(idxW), y_allB(idxW), 'LineWidth', 1.6); hold on;
            plot(tB(idxW), P_total(idxW), 'LineWidth', 1.6);
            grid on; box on;
            xlabel('Time'); ylabel('MW');
            title(sprintf('%s %s | July first week %d | avail=%s', STATE, scenName, yy, availStr), 'Interpreter','none');
            legend('Uncontrolled', 'Composite (Vmob+Vflex)', 'Location', 'best');

            pngPath = fullfile(plotDir, sprintf('%s_%s_avail%s_JulyWeek_%d.png', ...
                STATE, scenName, availStr, yy));
            saveas(fig, pngPath);
            close(fig);
        end
    end
end

fprintf('\nAll done (VIC, scenarios 3p2..3p6).\n');

%% ===================== Helpers =====================

function T = clean_csv(filename, delete_second_row, replace_header)
    opts = detectImportOptions(filename, 'NumHeaderLines', 0);
    T = readtable(filename, opts);
    if delete_second_row && height(T) >= 2, T(2,:) = []; end
    if replace_header
        ncols = width(T);
        if ncols < 27, error('File %s has %d columns; need at least 27.', filename, ncols); end
        newNames = [{'Year','Month','Day'}, arrayfun(@num2str, 1:24, 'UniformOutput', false)];
        T.Properties.VariableNames(1:27) = newNames;
    end
    for k = 4:27
        if ~isnumeric(T{:,k}), T{:,k} = str2double(string(T{:,k})); end
    end
end

function TT = to_hourly_tt(T, colname)
    Y=T.Year; M=T.Month; D=T.Day; nDays=height(T);
    t=NaT(nDays*24,1); y=zeros(nDays*24,1); p=1;
    for i=1:nDays
        base=datetime(Y(i),M(i),D(i),0,0,0);
        h=(0:23)'; ti=base+hours(h); vi=T{i,4:27}.';
        t(p:p+23)=ti; y(p:p+23)=vi; p=p+24;
    end
    TT=timetable(t,y,'VariableNames',{colname}); TT=sortrows(TT);
    bad=isnat(TT.t)|isnan(TT.(colname)); if any(bad), TT(bad,:)=[]; end
    TT.Properties.DimensionNames={'Time','Vars'};
end

function [TTa, TTb] = align_intersection(TTa, TTb)
    t_common = intersect(TTa.Time, TTb.Time);
    TTa = sortrows(TTa(ismember(TTa.Time, t_common), :));
    TTb = sortrows(TTb(ismember(TTb.Time, t_common), :));
end

function write_hourly_to_daily_csv(t, yMW, outPath)
    Y=year(t); M=month(t); D=day(t); H=hour(t);
    T=table(Y,M,D,H,yMW,'VariableNames',{'Year','Month','Day','Hour','MW'});
    days=unique(T(:,1:3));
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

function hours = scenario_charge_hours_from_name(scenFolderName)
    s = lower(scenFolderName);
    if contains(s,'peak_clipping')                   % 3p2
        hours = [1:4 11:15];
    elseif contains(s,'pv_firming_ramp')             % 3p3
        hours = 10:16;
    elseif contains(s,'workplace_day_evening_discharge') % 3p4
        hours = 9:16;
    elseif contains(s,'night_valley_morning_discharge')  % 3p5
        hours = 0:5;
    elseif contains(s,'near_optimal_flattening')         % 3p6
        hours = 8:16;
    else
        error('Scenario folder "%s" is not one of 3p2..3p6.', scenFolderName);
    end
end

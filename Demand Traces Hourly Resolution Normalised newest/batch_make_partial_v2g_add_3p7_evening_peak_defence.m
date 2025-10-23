%% make_3p7_from_vflex.m
% Build 3p7 composites using your existing Vflex (50/75/100), Vmob, and uncontrolled.
% Folder layout (per state):
%   <STATE>_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_partial_v2g/
%     ├─ <STATE>_RefYear_2023_STEP_CHANGE_POE10_allEV.csv      (uncontrolled, MW)
%     └─ 3p7_evening_peak_defence/
%         ├─ *mobility*.csv                                    (Vmob, normalised)
%         ├─ *Vflex*scaled_50.csv
%         ├─ *Vflex*scaled_75.csv
%         └─ *Vflex*scaled_100.csv
%
% Output:
%   <STATE>_3p7_evening_peak_defence_controlled_demand_MW_final_{50|75|100}.csv
%   plus July-first-week plots (2024/2040/2050)

clc; clear; close all;

%% === USER OPTIONS ===
years_to_plot  = [2024 2040 2050];
target_month   = 7;         % July
dtH            = 1;         % hours
f_shift        = 0.30;      % <=30% weekly energy shift budget (vs uncontrolled)
scen_folder    = '3p7_evening_peak_defence';
variant_tags   = {'50','75','100'};   % which Vflex variants to process

%% === FIND STATE FOLDERS ===
stateDirs = dir('*_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_partial_v2g');
stateDirs = stateDirs([stateDirs.isdir]);
if isempty(stateDirs)
    error('No folders matching "*_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_partial_v2g" were found.');
end

for s = 1:numel(stateDirs)
    statePath = fullfile(stateDirs(s).folder, stateDirs(s).name);
    [~, stateFolderName] = fileparts(statePath);
    STATE = extractBefore(stateFolderName, '_RefYear');

    fprintf('\n========== STATE: %s ==========\n', STATE);

    % Uncontrolled (MW) in state folder
    allEVList = dir(fullfile(statePath, '*_RefYear_2023_STEP_CHANGE_POE10_allEV.csv'));
    if isempty(allEVList)
        warning('  No "*_allEV.csv" in %s; skipping state.', statePath);
        continue;
    end
    file_allEV = fullfile(allEVList(1).folder, allEVList(1).name);
    TT_all  = to_hourly_tt(clean_csv(file_allEV, true, true), 'MW');   % MW

    % Scenario folder with Vmob + Vflex variants
    scenPath = fullfile(statePath, scen_folder);
    if ~exist(scenPath,'dir')
        warning('  Scenario folder "%s" missing in %s; skipping.', scen_folder, statePath);
        continue;
    end

    % Vmob file
    vmobList = dir(fullfile(scenPath, '*mobility*.csv'));
    if isempty(vmobList)
        warning('  No "*mobility*.csv" in %s; skipping state.', scenPath);
        continue;
    end
    file_Vmob = fullfile(vmobList(1).folder, vmobList(1).name);
    TT_mob = to_hourly_tt(clean_csv(file_Vmob, true, true), 'x');      % normalised

    % Align uncontrolled and Vmob once
    [TT_allA, TT_mobA] = align_intersection(TT_all, TT_mob);
    t_all = TT_allA.Time; y_all = TT_allA.MW; x_mob = TT_mobA.x;
    Y  = year(t_all); Hr = hour(t_all); Wk = week(t_all,'weekofyear');

    % Scale Vmob per year to 70% of uncontrolled energy
    P_mob = zeros(size(y_all));
    for yy = unique(Y).'
        idxY = (Y==yy);
        E_unctrl_y  = sum(y_all(idxY)) * dtH;   % MWh
        Emob_raw_y  = sum(x_mob(idxY)) * dtH;   % (normalised-units * hours)
        if Emob_raw_y <= 0
            error('  Vmob raw annual energy is zero for %s %d.', STATE, yy);
        end
        s07 = (0.70 * E_unctrl_y) / Emob_raw_y; % MW per unit of Vmob
        P_mob(idxY) = s07 * x_mob(idxY);
    end

    % Charge/discharge preference (3p7)
    [sign_pref, w_pref] = pref_sign_weight_3p7(Hr);

    % Output plot dir
    plotDir = fullfile(scenPath, 'plot_comparison');
    if ~exist(plotDir,'dir'), mkdir(plotDir); end

    % === For each Vflex participation variant (50/75/100) ===
    for v = 1:numel(variant_tags)
        tag = variant_tags{v};
        vflexList = dir(fullfile(scenPath, ['*Vflex*scaled_' tag '.csv']));
        if isempty(vflexList)
            warning('  No Vflex file "*scaled_%s.csv" in %s; skipping this variant.', tag, scenPath);
            continue;
        end
        file_Vflex = fullfile(vflexList(1).folder, vflexList(1).name);

        % Load Vflex (normalised magnitude already scaled by availability & participation)
        TT_flex = to_hourly_tt(clean_csv(file_Vflex, true, true), 'v');  % [0..1] magnitude
        % Align all three
        [TT_allB, TT_flexB] = align_intersection(TT_allA, TT_flex);
        [TT_allB, TT_mobB]  = align_intersection(TT_allB, timetable(TT_allA.Time, P_mob, 'VariableNames', {'mob'}));

        tB = TT_allB.Time; y_allB = TT_allB.MW; P_mobB = TT_mobB.mob; v_flex = TT_flexB.v;
        YB = year(tB); HrB = hour(tB); WkB = week(tB,'weekofyear');

        % Preference on aligned hours
        [sign_prefB, w_prefB] = pref_sign_weight_3p7(HrB);

        % --- Build flexible power with weekly neutrality and <=30% weekly shift ---
        P_flex = zeros(size(y_allB));
        for yy = unique(YB).'
            idxY = (YB==yy);
            for w = unique(WkB(idxY)).'
                idxYW = idxY & (WkB==w);
                if ~any(idxYW), continue; end

                E_unctrl_w = sum(y_allB(idxYW)) * dtH;            % MWh/week (uncontrolled)
                mag = max(0, min(1, v_flex(idxYW)));               % availability×participation (0..1)

                % signed, weighted signal (use magnitude from Vflex)
                u = sign_prefB(idxYW) .* w_prefB(idxYW) .* mag;

                % zero-mean weekly (energy-neutral flexible layer)
                u = u - mean(u);

                % normalise and scale to weekly shift budget (≤ 30% of uncontrolled week)
                umax = max(abs(u));
                if umax < 1e-12
                    P_flex(idxYW) = 0; continue;
                end
                u = u / umax;

                S = sum(abs(u));
                Pf = zeros(nnz(idxYW),1);
                if S >= 1e-12
                    lambda = (2 * f_shift * E_unctrl_w / dtH) / S; % MW scaling
                    Pf = lambda * u;
                end

                % neutrality nudge
                Ebias = sum(Pf) * dtH;
                if abs(Ebias) > 1e-9
                    Pf = Pf - (Ebias / (numel(Pf) * dtH));
                end
                P_flex(idxYW) = Pf;
            end
        end

        % Compose final MW profile
        P_total = P_mobB + P_flex;

        % === WRITE composite daily CSV into scenario folder ===
        outCsv = fullfile(scenPath, sprintf('%s_3p7_evening_peak_defence_controlled_demand_MW_final_%s.csv', ...
            STATE, tag));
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
            title(sprintf('%s 3p7 | July first week %d | avail=%s', STATE, yy, tag), 'Interpreter','none');
            legend('Uncontrolled', 'Composite (Vmob+Vflex)', 'Location', 'best');

            pngPath = fullfile(scenPath, 'plot_comparison', ...
                sprintf('%s_3p7_avail%s_JulyWeek_%d.png', STATE, tag, yy));
            saveas(fig, pngPath);
            close(fig);
        end
    end
end

fprintf('\nAll done (3p7 from existing Vflex + Vmob + uncontrolled).\n');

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

function [sign_pref, w_pref] = pref_sign_weight_3p7(hourVec)
% 3p7 heuristic:
%   Charge windows:     00–05 (40%), 10–16 (60%)
%   Discharge windows:  07–08 (30%), 17–20 (70%)
    H = hourVec(:);
    sign_pref = zeros(size(H));   % 0 = neutral, +1 charge, -1 discharge
    w_pref    = zeros(size(H));

    % Charge weights
    wC = zeros(size(H));
    wC(ismember(H,0:5))   = 0.40;
    wC(ismember(H,10:16)) = 0.60;
    idxC = wC>0; sign_pref(idxC)=+1; w_pref(idxC)=wC(idxC);

    % Discharge weights
    wD = zeros(size(H));
    wD(ismember(H,7:8))   = 0.30;
    wD(ismember(H,17:20)) = 0.70;
    idxD = wD>0; sign_pref(idxD)=-1; w_pref(idxD)=wD(idxD);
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

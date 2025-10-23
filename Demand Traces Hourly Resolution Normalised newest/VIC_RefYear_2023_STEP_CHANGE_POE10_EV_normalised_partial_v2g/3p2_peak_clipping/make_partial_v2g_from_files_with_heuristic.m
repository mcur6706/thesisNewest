%% make_partial_v2g_from_files_with_heuristic_ALIGN.m
% Robust alignment version: aligns by the intersection of timestamps.

clc; clear; close all;

%% === USER FILES (NSW example) ===
file_allEV  = 'VIC_RefYear_2023_STEP_CHANGE_POE10_allEV.csv'; % uncontrolled (MW)
file_Vmob   = 'VIC_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_3p2_peak_clipping_mobility_full.csv';
file_Vflex  = 'VIC_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_3p2_peak_clipping_Vflex_scaled_100.csv';

scenario_name = 'solar_soak_evening_v2g';   % matches scenario_charge_hours() below
years_to_plot = [2024 2040 2050];
target_month  = 7;       % July
f_shift       = 0.30;    % 30% weekly energy shift budget
dtH           = 1;       % hours

%% === 0) CLEAN, STANDARDISE, AND LONG-HOURLY TIMETABLES ===
TT_all  = to_hourly_tt(clean_csv(file_allEV,  true,  true),  'MW');   % uncontrolled (MW)
TT_mob  = to_hourly_tt(clean_csv(file_Vmob,   true,  true),  'x');    % normalised
TT_flex = to_hourly_tt(clean_csv(file_Vflex,  false, true),  'v');    % normalised 0..1

% --- Align by intersection of timestamps ---
t_common = intersect(intersect(TT_all.Time, TT_mob.Time), TT_flex.Time);
if isempty(t_common)
    error('No overlapping timestamps across the three files after cleaning.');
end
if height(TT_all) ~= numel(t_common) || height(TT_mob) ~= numel(t_common) || height(TT_flex) ~= numel(t_common)
    warning('Time axes differ. Using the intersection of %d timestamps.', numel(t_common));
end

TT_all  = TT_all(ismember(TT_all.Time,  t_common), :);   TT_all  = sortrows(TT_all);
TT_mob  = TT_mob(ismember(TT_mob.Time,  t_common), :);   TT_mob  = sortrows(TT_mob);
TT_flex = TT_flex(ismember(TT_flex.Time, t_common), :);  TT_flex = sortrows(TT_flex);

% Pull aligned vectors
t_all = TT_all.Time;
y_all = TT_all.MW;       % uncontrolled MW
v_mob = TT_mob.x;        % normalised (dimensionless)
v_flex= TT_flex.v;       % normalised (0..1)

% Calendar helpers
Y  = year(t_all); M = month(t_all); D = day(t_all);
Hr = hour(t_all);
wk = week(t_all,'weekofyear');

%% === 1) Heuristic from your smart-charging: charge_hours; Vflex = complement ===
defs = scenario_charge_hours();
if ~isfield(defs, scenario_name)
    error('Scenario "%s" not defined in scenario_charge_hours().', scenario_name);
end
charge_hours = defs.(scenario_name).charge_hours(:)';  % e.g., 10:16
is_charge_hr = ismember(Hr, charge_hours);

% Flex preference: +1 in charge hours (flex charges with smart), -1 otherwise (discharge)
u_pref = ones(size(Hr));
u_pref(~is_charge_hr) = -1;

%% === 2) Build P_mob (70% annual of uncontrolled, per year) and P_flex (weekly) ===
P_mob   = zeros(size(y_all));
P_flex  = zeros(size(y_all));
P_total = zeros(size(y_all));

years = unique(Y);
for y = years(:)'
    idxY = (Y==y);

    % Uncontrolled annual MWh for this year
    E_unctrl_y = sum(y_all(idxY))*dtH;

    % Scale Vmob so annual energy = 70% of uncontrolled
    Emob_raw_y = sum(v_mob(idxY))*dtH;
    if Emob_raw_y <= 0
        error('Vmob raw annual energy is zero/negative for %d.', y);
    end
    s07 = (0.7 * E_unctrl_y) / Emob_raw_y;
    P_mob(idxY) = s07 * v_mob(idxY);

    % Vflex per week: zero-mean and shift <= 30% of uncontrolled weekly MWh
    weeks_in_y = unique(wk(idxY));
    for w = weeks_in_y(:)'
        idxYW = idxY & (wk==w);
        if ~any(idxYW), continue; end

        % Weekly uncontrolled energy (budget)
        E_unctrl_w = sum(y_all(idxYW)) * dtH;

        % Preference (±1) times magnitude (0..1) from v_flex
        u = u_pref(idxYW) .* max(0, min(1, v_flex(idxYW)));

        % Zero-mean within the week (so Vflex is a reshaper)
        u = u - mean(u);

        % Normalise to unit peak
        umax = max(abs(u));
        if umax < 1e-9
            P_flex(idxYW) = 0;
            continue;
        end
        u = u / umax; % |u| <= 1

        % Choose lambda for weekly 30% shift: 0.5*sum(|Pf|)*dt = f_shift*E_unctrl_w
        S = sum(abs(u));
        lambda = (S<1e-12) * 0 + (S>=1e-12) * (2*f_shift*E_unctrl_w/dtH) / S;
        Pf = lambda * u; % MW

        % Enforce exact weekly neutrality
        Ebias = sum(Pf)*dtH;
        if abs(Ebias) > 1e-9
            Pf = Pf - (Ebias/(numel(Pf)*dtH));
        end

        P_flex(idxYW) = Pf;
    end

    % Compose
    P_total(idxY) = P_mob(idxY) + P_flex(idxY);
end

%% === 3) Plot first week of July (2024, 2040, 2050) vs uncontrolled ===
for y = years_to_plot
    idxJul = (Y==y) & (M==target_month);
    if ~any(idxJul)
        warning('No data for July %d.', y); continue;
    end

    days_jul = unique(D(idxJul));
    first7 = days_jul(1:min(7, numel(days_jul)));
    idxW = (Y==y) & (M==target_month) & ismember(D, first7);

    t_plot = t_all(idxW);
    u_plot = y_all(idxW);    % uncontrolled MW
    c_plot = P_total(idxW);  % composite (Vmob+Vflex)

    figure('Color','w','Name',sprintf('NSW July first week %d', y));
    plot(t_plot, u_plot, 'LineWidth', 1.6); hold on;
    plot(t_plot, c_plot, 'LineWidth', 1.6);
    grid on; box on;
    xlabel('Time'); ylabel('MW');
    title(sprintf('NSW EV — Uncontrolled vs Composite (Vmob+Vflex) | First week of July %d', y));
    legend('Uncontrolled', 'Composite (Vmob+Vflex)', 'Location', 'best');
end

%% ===================== Helpers =====================

function T = clean_csv(filename, delete_second_row, replace_header)
    opts = detectImportOptions(filename, 'NumHeaderLines', 0);
    T = readtable(filename, opts);

    if delete_second_row && height(T) >= 2
        T(2,:) = [];
    end

    if replace_header
        ncols = width(T);
        if ncols < 27
            error('File %s has %d columns; need at least 27 (Year,Month,Day,1..24).', filename, ncols);
        end
        newNames = [{'Year','Month','Day'}, arrayfun(@num2str, 1:24, 'UniformOutput', false)];
        T.Properties.VariableNames(1:27) = newNames;
    end

    % Force numeric for hour columns
    for k = 4:27
        if ~isnumeric(T{:,k})
            T{:,k} = str2double(string(T{:,k}));
        end
    end
end

function TT = to_hourly_tt(T, colname)
    % Convert wide daily (Year,Month,Day,1..24) to long hourly timetable
    Y = T.Year; M = T.Month; D = T.Day;
    nDays = height(T);

    t = NaT(nDays*24,1);
    y = zeros(nDays*24,1);

    ptr = 1;
    for i = 1:nDays
        base = datetime(Y(i), M(i), D(i), 0,0,0);
        hours24 = (0:23)';
        ti = base + hours(hours24);
        vi = T{i, 4:27}.';  % 24 values

        t(ptr:ptr+23) = ti;
        y(ptr:ptr+23) = vi;
        ptr = ptr + 24;
    end

    TT = timetable(t, y, 'VariableNames', {colname});
    TT = sortrows(TT);
    % Drop NaT / NaN if any
    bad = isnat(TT.t) | isnan(TT.(colname));
    if any(bad)
        TT(bad,:) = [];
    end
    TT.Properties.DimensionNames = {'Time','Variables'};
end

function defs = scenario_charge_hours()
% Define charging windows from your smart-charging reshape.
defs = struct();
defs.solar_soak_evening_v2g.charge_hours = 10:16;  % midday smart charge
% Add others here as needed:
% defs.peak_clipping.charge_hours = [1:4 11:15];
% defs.pv_firming_ramp.charge_hours = 10:16;
% defs.workplace_day_evening_discharge.charge_hours = 9:16;
% defs.night_valley_morning_discharge.charge_hours = 0:5;
% defs.near_optimal_flattening.charge_hours = 8:16;
end

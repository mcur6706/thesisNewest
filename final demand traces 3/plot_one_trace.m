%% plot_first_week_two_traces_3years.m
% Plots the first week (168 hours) of two demand traces for:
%   a) July 2024, b) July 2040, c) July 2050
% Assumes CSVs laid out as: Year,Month,Day,1,2,...,24 (one row per day).
% Auto-handles a single header row.

clc; clear; close all;

fileA = 'NSW_uncontrolled_finalDemand_MW';                 % without .csv is fine
fileB = 'NSW_RefYear_2023_STEP_CHANGE_POE10_OPSO_MODELLING_PVLITE';

targetYears  = [2024 2040 2050];
targetMonth  = 7;     % July
NfirstWeek   = 168;   % 7 days * 24 hours

% Prep figure
tiledlayout(3,1,'Padding','compact','TileSpacing','compact');
titles = ["July 2024 – First Week","July 2040 – First Week","July 2050 – First Week"];

for k = 1:numel(targetYears)
    yr = targetYears(k);
    [tA, yA] = load_year_month_hours(fileA, yr, targetMonth);
    [tB, yB] = load_year_month_hours(fileB, yr, targetMonth);

    if numel(yA) < NfirstWeek || numel(yB) < NfirstWeek
        error('Year %d July has fewer than %d hourly points in one of the traces.', yr, NfirstWeek);
    end

    tA1 = tA(1:NfirstWeek); yA1 = yA(1:NfirstWeek);
    tB1 = tB(1:NfirstWeek); yB1 = yB(1:NfirstWeek);

    nexttile; hold on; grid on; box on;
    plot(tA1, yA1, 'LineWidth', 1.8);
    plot(tB1, yB1, 'LineWidth', 1.8);
    ylabel('MW');
    title(titles(k));
    if k == 1
        legend({'VIC\_uncontrolled\_finalDemand\_MW', ...
                'VIC\_OPSO\_modelling\_PVLITE\_MW'}, ...
                'Location','best');
    end
    xlim([tA1(1) tA1(1)+days(7)]);
end
xlabel('Time');

%% ---------------- Helper: extract July of a given year ----------------
function [t, y] = load_year_month_hours(filename, targetYear, targetMonth)
    % Accept bare name or with extension
    if ~contains(filename, '.csv'), filename = [filename '.csv']; end
    if ~isfile(filename), error('File not found: %s', filename); end

    % Read; remove non-numeric header rows
    M = readmatrix(filename);                 % NaN for header text if present
    keep = all(~isnan(M(:,1:3)), 2);          % numeric Year/Month/Day rows only
    M = M(keep, :);

    if size(M,2) < 27
        error('Expected at least 27 columns (Year,Month,Day,1..24) in %s', filename);
    end

    % Filter by target year & month
    idx = (M(:,1) == targetYear) & (M(:,2) == targetMonth);
    M = M(idx, :);
    if isempty(M)
        error('No rows found for %d-%02d in %s', targetYear, targetMonth, filename);
    end

    Y  = M(:,1); Mo = M(:,2); D = M(:,3);
    H  = M(:,4:27);                             % 24 hourly columns

    baseDates  = datetime(Y, Mo, D);            % one per row (day)
    nDays      = numel(baseDates);
    hoursOfDay = 0:23;                          % interpret cols 1..24 as 00:00..23:00

    % Build hourly timestamps and values (column vectors)
    t = datetime(repelem(baseDates, 24)) + minutes(repmat(hoursOfDay, 1, nDays)*60)'; %#ok<*DATST>
    y = reshape(H.', [], 1);
end

%% plot_one_trace_year.m
% Plot a single demand trace for a whole year (all months).
% Assumes CSV layout: Year,Month,Day,1,2,...,24 (one row per day).
% Auto-skips a single header row if present.

clc; clear; close all;

filename   = 'NSW_2p2_peak_clipping_controlled_demand_MW_final.csv';  % <- change me
targetYear = 2040;                                    % <- change me

[t, y] = load_year_hours(filename, targetYear);

figure('Color','w','Name','Yearly Demand Trace');
plot(t, y, 'LineWidth', 1.6); grid on; box on;
xlabel('Time');
ylabel('Demand (MW)');
title(sprintf('%s — Hourly Demand (%d)', erase(filename, '.csv'), targetYear));
xlim([datetime(targetYear,1,1) datetime(targetYear,12,31,23,59,59)]);
datetick('x','mmm','keeplimits');

%% ---------------- Helper: extract all months of a given year ----------------
function [t, y] = load_year_hours(filename, targetYear)
    if ~contains(filename, '.csv'), filename = [filename '.csv']; end
    if ~isfile(filename), error('File not found: %s', filename); end

    M = readmatrix(filename);                 % NaN for header text if present
    keep = all(~isnan(M(:,1:3)), 2);          % numeric Year/Month/Day rows only
    M = M(keep, :);

    if size(M,2) < 27
        error('Expected at least 27 columns (Year,Month,Day,1..24) in %s', filename);
    end

    % Filter by year
    M = M(M(:,1) == targetYear, :);
    if isempty(M)
        error('No rows found for year %d in %s', targetYear, filename);
    end

    Y  = M(:,1); Mo = M(:,2); D = M(:,3);
    H  = M(:,4:27);                             % 24 hourly columns

    baseDates  = datetime(Y, Mo, D);            % one per row (day)
    nDays      = numel(baseDates);
    hoursOfDay = 0:23;                          % columns 1..24 => 00:00..23:00

    % Build hourly timestamps and values
    t = datetime(repelem(baseDates, 24)) + minutes(repmat(hoursOfDay, 1, nDays)*60)'; %#ok<*DATST>
    y = reshape(H.', [], 1);
end

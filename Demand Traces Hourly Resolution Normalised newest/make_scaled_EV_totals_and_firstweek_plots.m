function process_ev_flex_and_plot()
% process_ev_flex_and_plot.m
% - Cleans & standardizes CSVs (drop first 2 rows; add canonical header)
% - Builds total EV demand = Vmob + Vflex
% - Optional annual Vflex (zero-mean) neutrality with efficiency
% - Scales total annual energy to match AEMO uncontrolled per year
% - Plots first-week-of-July comparisons (2024, 2040, 2050)
%
% Assumes CSV rows = one day: Year,Month,Day,1,2,...,24  (24 hourly powers, MW)
% Works per state / scenario / availability using your naming convention.

clc; close all;

%% ===================== USER INPUTS =====================
mainDir     = pwd;                 % your "main" folder
states      = {"NSW"};             % e.g., {"NSW","VIC","QLD","SA","TAS"}
scenarios   = {"3p1_solar_soak_evening_v2g"};  % folder token & name token in files
availList   = {"100"};             % {"50","75","100"} etc.

yearsToPlot = [2024 2040 2050];
monthToPlot = 7;      % July
doNeutralizeVflex = true;   % set false to skip neutrality
eta_roundtrip     = 0.90;   % discharge = charge / eta (annual neutrality rule)

% Patterns (edit only if your names differ):
% mobility (one per state+scenario):
mobPat = "%s_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_%s_mobility_full.csv";
% vflex (per state+scenario+avail):
% example: NSW_..._3p1_solar_soak_evening_v2g_Vflex_scaled_100.csv
vflexPat = "%s_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_%s_Vflex_scaled_%s.csv";
% uncontrolled (per state):
unctrlPat = "%s_RefYear_2023_STEP_CHANGE_POE10_allEV.csv";  % AEMO "uncontrolled"

outFigDir = fullfile(mainDir, "fig_firstweek_july");
if ~exist(outFigDir, 'dir'); mkdir(outFigDir); end
%% =======================================================

% Canonical header string
canonHeader = composeCanonicalHeader();

for s = 1:numel(states)
    ST = states{s};

    % ---------- Uncontrolled per-state ----------
    unctrlFile = fullfile(mainDir, ST, sprintf(unctrlPat, ST));
    assert(exist(unctrlFile,'file')==2, "Missing uncontrolled file: %s", unctrlFile);

    % Clean & read uncontrolled
    ensure_standard_header(unctrlFile, canonHeader);
    T_un = read_ev_table(unctrlFile);   % table: Year,Month,Day,h1..h24

    for k = 1:numel(scenarios)
        scen = scenarios{k};

        % mobility path (lives at state/scenario/)
        mobFile = fullfile(mainDir, ST, scen, sprintf(mobPat, ST, scen));
        assert(exist(mobFile,'file')==2, "Missing mobility file: %s", mobFile);
        ensure_standard_header(mobFile, canonHeader);
        T_mob = read_ev_table(mobFile);

        for a = 1:numel(availList)
            avail = availList{a};

            % vflex path (lives at state/scenario/avail/)
            vflexFile = fullfile(mainDir, ST, scen, avail, sprintf(vflexPat, ST, scen, avail));
            assert(exist(vflexFile,'file')==2, "Missing Vflex file: %s", vflexFile);
            ensure_standard_header(vflexFile, canonHeader);
            T_vf = read_ev_table(vflexFile);

            % --- align dates across all three (inner-join by Y/M/D) ---
            [T_mob2, T_vf2, T_un2] = align_by_YMD(T_mob, T_vf, T_un);

            % --- optional neutrality of Vflex (per year) ---
            if doNeutralizeVflex
                T_vf2 = neutralize_vflex_annually(T_vf2, eta_roundtrip);
            end

            % --- scale Vmob+Vflex annually to match uncontrolled energy ---
            T_tot = T_mob2;
            Hcols = hourCols();
            T_tot{:,Hcols} = T_mob2{:,Hcols} + T_vf2{:,Hcols};

            T_tot_scaled = scale_total_to_uncontrolled(T_tot, T_un2);

            % ============== PLOTS (first week of July) ==============
            for yy = 1:numel(yearsToPlot)
                Y = yearsToPlot(yy);

                [tUn, yUn]   = pick_week(T_un2,   Y, monthToPlot);
                [tTot, yTot] = pick_week(T_tot_scaled, Y, monthToPlot);

                if isempty(yUn) || isempty(yTot)
                    warning('No July data for %s %s %s in %d.', ST, scen, avail, Y);
                    continue;
                end

                fig = figure('Color','w','Position',[100 100 1100 420]);
                plot(tUn,  yUn,  'LineWidth',1.6); hold on;
                plot(tTot, yTot, 'LineWidth',1.6);
                grid on; xlim([tTot(1) tTot(end)]);
                ylabel('EV demand (MW)');
                title(sprintf('%s – %s – %s | First week of July %d', ST, scen, avail, Y), 'Interpreter','none');
                legend({'Uncontrolled (AEMO)','Vmob+Vflex (scaled)'}, 'Location','best');
                datetick('x','dd-mmm HH:MM','keeplimits');

                figname = sprintf('%s_%s_%s_JulyFirstWeek_%d.png', ST, scen, avail, Y);
                exportgraphics(fig, fullfile(outFigDir, figname), 'Resolution', 180);
                close(fig);
            end

            % (Optional) write back the scaled totals as a CSV alongside inputs
            outCSV = fullfile(mainDir, ST, scen, avail, ...
                sprintf('%s_%s_%s_Vt_scaled.csv', ST, scen, avail));
            write_ev_table(outCSV, T_tot_scaled, canonHeader);
        end
    end
end

fprintf('\nDone. Figures saved in: %s\n', outFigDir);
end

%% ======================= HELPERS =======================

function header = composeCanonicalHeader()
% "Year,Month,Day,1,2,...,24"
hdr = ["Year","Month","Day", string(1:24)];
header = strjoin(hdr, ',');
end

function ensure_standard_header(csvPath, canonHeader)
% Deletes first 2 rows, then writes canonical header as first row.
% Rewrites the file in-place (no .bak).
raw = readlines(csvPath, 'EmptyLineRule','skip');
if numel(raw) < 3
    error('File too short to clean (need >= 3 lines): %s', csvPath);
end
% drop first 2 lines
raw = raw(3:end);

% If the first remaining line still looks like a header (contains letters),
% we will drop it and trust data starts on next line.
if ~isempty(raw) && any(isstrprop(raw(1), 'alpha'))
    raw = raw(2:end);
end
% Prepend canonical header
raw = [string(canonHeader); raw];

% Overwrite
fid = fopen(csvPath, 'w');
assert(fid>0, 'Failed to open for write: %s', csvPath);
cleanup = onCleanup(@() fclose(fid));
fprintf(fid, '%s\n', raw);
end

function T = read_ev_table(csvPath)
% Returns table with vars: Year,Month,Day,h1..h24 (double)
opts = detectImportOptions(csvPath, 'NumHeaderLines', 0);
% Force variable names
varNames = ["Year","Month","Day", "h"+string(1:24)];
opts.VariableNames = cellstr(varNames);
opts.SelectedVariableNames = opts.VariableNames;
% All numeric
opts = setvartype(opts, varNames, 'double');
T = readtable(csvPath, opts);
% Basic sanity
if width(T) < 27
    error('Expected 27 columns (Year,Month,Day,1..24). Got %d in %s', width(T), csvPath);
end
end

function write_ev_table(csvPath, T, canonHeader)
% Write table back out with canonical header
fid = fopen(csvPath, 'w');  assert(fid>0);
cleanup = onCleanup(@() fclose(fid));
fprintf(fid, '%s\n', canonHeader);
fmt = [repmat('%d,',1,3), repmat('%.9f,',1,23), '%.9f\n']; % 27 cols
H = hourCols();
for i = 1:height(T)
    row = [T.Year(i), T.Month(i), T.Day(i), T{i,H}];
    fprintf(fid, fmt, row);
end
end

function H = hourCols()
H = 4:27; % columns for hours 1..24 in our table
end

function [T1, T2, T3] = align_by_YMD(A, B, C)
% Inner-join 3 tables on Y/M/D, keeping hour arrays.
key = {'Year','Month','Day'};
T1 = A; T2 = B; T3 = C;

% Add a join key
T1.key = datetime(T1.Year, T1.Month, T1.Day);
T2.key = datetime(T2.Year, T2.Month, T2.Day);
T3.key = datetime(T3.Year, T3.Month, T3.Day);

% Keep intersection of dates
K = intersect(intersect(T1.key, T2.key), T3.key);

T1 = T1(ismember(T1.key, K), :);
T2 = T2(ismember(T2.key, K), :);
T3 = T3(ismember(T3.key, K), :);

% Sort by date
[~,i1] = sort(T1.key); T1 = T1(i1,:);
[~,i2] = sort(T2.key); T2 = T2(i2,:);
[~,i3] = sort(T3.key); T3 = T3(i3,:);

T1.key = []; T2.key = []; T3.key = [];
end

function T_out = neutralize_vflex_annually(T_in, eta)
% Enforce: sum(discharge) = sum(charge)/eta, per year.
% Convention: +ve = charging (load), -ve = discharging (generation).
T_out = T_in;
H = hourCols();
yrs = unique(T_in.Year(:))';
for Y = yrs
    idx = (T_in.Year==Y);
    M = T_in{idx,H};  % daily rows, 24 cols
    v = M(:);

    C = sum(v(v>0));         % total charge (MW·h per row-hour)
    D = -sum(v(v<0));        % total discharge magnitude

    if C==0 || D==0
        % nothing to do (no flex activity); keep as-is
        continue;
    end

    D_target = C/eta;                 % desired discharge
    scaleNeg = D_target / D;          % scale for negative values

    v2 = v;
    negMask = v<0;
    v2(negMask) = v(negMask) * scaleNeg;

    % reshape back
    M2 = reshape(v2, size(M));
    T_out{idx,H} = M2;
end
end

function T_scaled = scale_total_to_uncontrolled(T_tot, T_un)
% For each year, scale total so that annual MWh equals uncontrolled.
% Returns scaled copy of T_tot.

T_scaled = T_tot;
H = hourCols();
yrs = intersect(unique(T_tot.Year(:))', unique(T_un.Year(:))');

for Y = yrs
    it = (T_tot.Year==Y);
    iu = (T_un.Year==Y);

    Etot = sum(T_tot{it,H}, 'all'); % MW-h per hour value (since 1h)
    Eun  = sum(T_un{iu,H},  'all');

    if Etot<=0 || Eun<=0
        warning('Non-positive annual energy for Y=%d; skipping scale.', Y);
        continue;
    end

    s = Eun / Etot;
    T_scaled{it,H} = T_tot{it,H} * s;
end
end

function [t, y] = pick_week(T, Y, monthNum)
% First 7 days of given month as a continuous hourly vector.
H = hourCols();
ix = find(T.Year==Y & T.Month==monthNum);
if isempty(ix)
    t = []; y = [];
    return;
end
% take first 7 days present
ix = ix(1:min(7, numel(ix)));
days = T(ix, :);

% build datetime vector with per-hour stamps
n = numel(ix)*24;
y = zeros(n,1);
t = NaT(n,1);

ptr = 1;
for r = 1:height(days)
    YR = days.Year(r); MO = days.Month(r); DY = days.Day(r);
    base = datetime(YR,MO,DY,0,0,0);
    hours = 0:23;
    idx = ptr:(ptr+23);
    t(idx) = base + hours/24;
    y(idx) = days{r,H};
    ptr = ptr + 24;
end
end

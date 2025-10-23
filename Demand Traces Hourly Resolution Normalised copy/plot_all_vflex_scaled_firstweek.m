%% plot_all_vflex_scaled_firstweek.m
% Finds every "*_partial_v2g/<scenario>/*_Vflex_scaled_{100,75,50}.csv",
% plots the FIRST WEEK (≤7 days) as a 3-row subplot, and saves a PNG in
% the same scenario subfolder. Just click Run.

clc;

% Root = this script's folder (so you can just click Run)
scriptPath = mfilename('fullpath');
if isempty(scriptPath), ROOT = pwd; else, ROOT = fileparts(scriptPath); end
fprintf('Root: %s\n', ROOT);

% Find all state partial_v2g folders
stateDirs = dir(fullfile(ROOT, '*_partial_v2g'));
stateDirs = stateDirs([stateDirs.isdir]);

if isempty(stateDirs)
    warning('No "*_partial_v2g" folders found under %s', ROOT);
end

processed = 0;
for s = 1:numel(stateDirs)
    statePath = fullfile(stateDirs(s).folder, stateDirs(s).name);
    scenDirs = dir(statePath);
    scenDirs = scenDirs([scenDirs.isdir]);
    scenDirs = scenDirs(~ismember({scenDirs.name},{'.','..'}));

    for j = 1:numel(scenDirs)
        scenPath = fullfile(scenDirs(j).folder, scenDirs(j).name);

        % Find scaled files
        f100 = dir(fullfile(scenPath, '*_Vflex_scaled_100.csv'));
        f75  = dir(fullfile(scenPath, '*_Vflex_scaled_75.csv'));
        f50  = dir(fullfile(scenPath, '*_Vflex_scaled_50.csv'));

        if isempty(f100) || isempty(f75) || isempty(f50)
            % Skip scenarios without all 3 files
            continue;
        end

        try
            in100 = fullfile(f100(1).folder, f100(1).name);
            in75  = fullfile(f75(1).folder,  f75(1).name);
            in50  = fullfile(f50(1).folder,  f50(1).name);
            plot_one_scenario_firstweek(in100, in75, in50);
            processed = processed + 1;
        catch ME
            warning('Plot failed for %s\n  -> %s', scenPath, ME.message);
        end
    end
end

fprintf('\nFinished. Plotted %d scenario(s).\n', processed);


%% =============== helpers ===============

function plot_one_scenario_firstweek(f100, f75, f50)
% Read the 3 scaled CSVs, take the first week, make a 3-row subplot PNG.

T100 = readtable(f100, 'VariableNamingRule','preserve');
T75  = readtable(f75,  'VariableNamingRule','preserve');
T50  = readtable(f50,  'VariableNamingRule','preserve');

% Coerce Y/M/D & clean, pull 24h values
[tc100, V100] = coerce_and_clean_time(T100(:,1:3), T100{:,4:27});
[~,     V75 ] = coerce_and_clean_time(T75(:,1:3),  T75{:,4:27});
[~,     V50 ] = coerce_and_clean_time(T50(:,1:3),  T50{:,4:27});

HOURS_PER_DAY = 24;
assert(size(V100,2)==HOURS_PER_DAY && size(V75,2)==HOURS_PER_DAY && size(V50,2)==HOURS_PER_DAY, ...
    'Scaled files must have 24 hourly columns.');

% First week (≤7 days if file is short)
numDays = size(V100,1);
useDays = min(7, numDays);
V100w = V100(1:useDays, :);
V75w  = V75(1:useDays,  :);
V50w  = V50(1:useDays,  :);

% Build hourly datetime axis
dtDaily  = build_datetime_series(tc100(1:useDays,:));   % midnight per day
dtHourly = dtDaily + hours(0:23);                       % days×24
t        = reshape(dtHourly.', [], 1);

y100 = reshape(V100w.', [], 1);
y75  = reshape(V75w.' , [], 1);
y50  = reshape(V50w.' , [], 1);

% Plot
% Plot
[folder, base, ~] = fileparts(f100);
stem = regexprep(base, '_Vflex_scaled_100$', '');

fig = figure('Color','w','Position',[100 100 1100 650], 'Name',[stem ' first-week Vflex scaled']);
tl  = tiledlayout(fig, 3, 1, 'TileSpacing','compact', 'Padding','compact');

ax1 = nexttile; plot(t, y100, 'LineWidth', 0.9); grid on;
title('V_{flex\_scaled\_100} — first week','Interpreter','tex');
ylabel('V_{flex\_scaled\_100} (MW)','Interpreter','tex');  % <-- updated
xlim([t(1) t(end)]);

ax2 = nexttile; plot(t, y75, 'LineWidth', 0.9); grid on;
title('V_{flex\_scaled\_75} — first week','Interpreter','tex');
ylabel('V_{flex\_scaled\_75} (MW)','Interpreter','tex');   % <-- updated
xlim([t(1) t(end)]);

ax3 = nexttile; plot(t, y50, 'LineWidth', 0.9); grid on;
title('V_{flex\_scaled\_50} — first week','Interpreter','tex');
ylabel('V_{flex\_scaled\_50} (MW)','Interpreter','tex');   % <-- updated
xlabel('Time'); 
xlim([t(1) t(end)]);
set([ax1 ax2 ax3], 'XTickLabelRotation', 0);
ax3.XAxis.TickLabelFormat = 'dd-MMM-uuuu';

sgtitle(tl, strrep(stem,'_','\_'), 'Interpreter','tex');

pngPath = fullfile(folder, [stem '_Vflex_scaled_firstweek.png']);
exportgraphics(fig, pngPath, 'Resolution', 150);
close(fig);


fprintf('Saved first-week subplot: %s\n', pngPath);
end


function [timeColsOut, valuesOut] = coerce_and_clean_time(timeColsIn, valuesIn)
% Coerce Var1..Var3 to numeric Y/M/D and drop invalid rows.
Y = str2double(string(timeColsIn{:,1}));
M = str2double(string(timeColsIn{:,2}));
D = str2double(string(timeColsIn{:,3}));

valid = isfinite(Y) & isfinite(M) & isfinite(D) & ...
        (M >= 1 & M <= 12) & (D >= 1 & D <= 31);

if ~any(valid), error('No valid Year/Month/Day rows found.'); end
if any(~valid)
    warning('Dropped %d invalid Y/M/D row(s).', sum(~valid));
end

timeColsOut = table(Y(valid), M(valid), D(valid), ...
    'VariableNames', timeColsIn.Properties.VariableNames(1:3));
valuesOut   = valuesIn(valid, :);
end

function dt = build_datetime_series(timeCols)
% Build a daily datetime vector (midnight) from Var1..Var3.
Y = str2double(string(timeCols{:,1}));
M = str2double(string(timeCols{:,2}));
D = str2double(string(timeCols{:,3}));
dt = datetime(Y, M, D, 0,0,0);
if any(isnat(dt))
    error('Invalid dates while building time axis.');
end
end

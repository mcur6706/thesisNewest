%% Reshape EV fleet traces across all STEP_CHANGE POE10 EV files in this folder.
% This script loads the normalised MW traces, reshapes the reference week (hours 102-269)
% according to a set of coordination heuristics, rebuilds the full-length traces
% using the original daily scaling factors, and saves the results next to the
% inputs.  It also produces comparison plots for the baseline and each reshaped
% weekly template for the charging-only profiles.
%
% Input expectation:
%   * Files follow the naming convention "*_RefYear_2023_STEP_CHANGE_POE10_EV_normalised.csv".
%   * Each CSV contains the columns Year, Month, Day followed by 24 hourly load
%     values in MW for that day.
%   * The data set spans multiple years where each day is a scalar multiple of a
%     7-day reference profile.  The reference week for reshaping is taken from
%     hours 102-269 (inclusive) when the trace is treated as an hourly series.
%
% Usage:
%   Place this script in the same directory as the CSV files, then run it from
%   MATLAB (for example with the "Run" button or the RUN command).  The script
%   will iterate over every matching CSV, write the reshaped traces into a
%   sub-folder named "<file>_reshaped" next to each input, and export a weekly
%   comparison plot as a PNG inside the same sub-folder.

clear;
clc;

scriptPath = mfilename('fullpath');
if isempty(scriptPath)
    scriptDir = pwd;
else
    scriptDir = fileparts(scriptPath);
end

pattern = '*_RefYear_2023_STEP_CHANGE_POE10_EV_normalised.csv';
inputFiles = dir(fullfile(scriptDir, pattern));

if isempty(inputFiles)
    error('No files matching "%s" were found in %s.', pattern, scriptDir);
end

scenarioDefs = local_scenario_definitions();
scenarioNames = fieldnames(scenarioDefs);

startHour = 102;            % 1-based hour index for the reference week start
hoursPerDay = 24;
weekLength = 7 * hoursPerDay;
baseStartDay = floor((startHour - 1) / hoursPerDay) + 1; % day index of first template day
baseHours = startHour:(startHour + weekLength - 1);

for fileIdx = 1:numel(inputFiles)
    inputName = inputFiles(fileIdx).name;
    inputPath = fullfile(scriptDir, inputName);
    fprintf('\nProcessing %s\n', inputName);

    data = readtable(inputPath);
    if width(data) < 27
        error('Input file %s does not contain the expected 24 hourly columns.', inputName);
    end

    timeCols = data(:, 1:3);
    hourColNames = data.Properties.VariableNames(4:end);
    values = data{:, 4:end};

    if size(values, 2) ~= hoursPerDay
        error('Detected %d hourly columns in %s; expected %d.', size(values, 2), inputName, hoursPerDay);
    end

    numDays = size(values, 1);
    hourlySeries = reshape(values.', [], 1);

    if baseHours(end) > numel(hourlySeries)
        error('Reference week (hours %d-%d) exceeds the available data in %s.', ...
            baseHours(1), baseHours(end), inputName);
    end

    baseWeekVector = hourlySeries(baseHours);
    baseWeek = reshape(baseWeekVector, hoursPerDay, []).';

    % Map every day in the trace back to one of the 7 template days using the
    % original reference week (hours 102-269).  The resulting scale factors are
    % reused for all scenarios so the remainder of the trace is rebuilt by
    % tiling the reshaped week with the historic daily energy multipliers.
    templateIdxPerDay = mod((1:numDays)' - baseStartDay, 7) + 1;
    dailyScales = zeros(numDays, 1);
    for day = 1:numDays
        baseDay = baseWeek(templateIdxPerDay(day), :);
        dayValues = values(day, :);
        dailyScales(day) = compute_daily_scale(dayValues, baseDay);
    end

    scenarioWeeks = struct();            % charging-only templates

    [~, inputStem, ~] = fileparts(inputName);
    outDir = fullfile(scriptDir, [inputStem '_reshaped']);
    if ~exist(outDir, 'dir')
        mkdir(outDir);
    end

    for scenIdx = 1:numel(scenarioNames)
        scenId = scenarioNames{scenIdx};
        rule = scenarioDefs.(scenId);

        templateWeek = zeros(size(baseWeek));
        for dayIdx = 1:size(baseWeek, 1)
            chargeDay = apply_day_rule(baseWeek(dayIdx, :), rule);
            templateWeek(dayIdx, :) = chargeDay;
        end

        reshapedValues = zeros(size(values));
        for day = 1:numDays
            templateIdx = templateIdxPerDay(day);
            scale = dailyScales(day);
            reshapedValues(day, :) = templateWeek(templateIdx, :) * scale;
        end

        validate_energy_preservation(baseWeek, templateWeek, scenId);

        scenarioWeeks.(scenId) = templateWeek;

        outTable = [timeCols, array2table(reshapedValues, 'VariableNames', hourColNames)];
        outFile = fullfile(outDir, sprintf('%s_%s.csv', inputStem, scenId));
        writetable(outTable, outFile);
        fprintf('  %s scenario written to %s\n', scenId, outFile);
    end

    comparisonFig = plot_weekly_comparison(baseWeek, scenarioWeeks, scenarioNames);
    comparisonTitle = sprintf('%s charging weekly comparison', inputStem);
    sgtitle(comparisonFig, comparisonTitle, 'Interpreter', 'none');

    figPath = fullfile(outDir, sprintf('%s_weekly_comparison_charging.png', inputStem));
    saveas(comparisonFig, figPath);
    fprintf('  Charging weekly comparison plot saved to %s\n', figPath);

    % Visualise the historic scale factors that are applied week-by-week when
    % rebuilding the full trace from the reshaped reference week.
    dayDates = datetime(data{:, 1}, data{:, 2}, data{:, 3});
    rawWeekIndex = floor(((1:numDays)' - baseStartDay) / 7);
    minWeekIndex = min(rawWeekIndex);
    weekIdxShifted = rawWeekIndex - minWeekIndex + 1;

    daySerial = datenum(dayDates);
    weekScaleValues = accumarray(weekIdxShifted, dailyScales, [], @mean, NaN);
    weekStartSerial = accumarray(weekIdxShifted, daySerial, [], @min, NaN);
    weekStartDates = datetime(weekStartSerial, 'ConvertFrom', 'datenum');

    validWeeks = ~isnan(weekScaleValues) & ~isnat(weekStartDates);

    scalingFig = figure('Name', 'Historic scaling factors', 'NumberTitle', 'off');
    subplot(2, 1, 1);
    plot(dayDates, dailyScales, 'LineWidth', 1.1);
    grid on;
    title(sprintf('%s daily scaling factors', inputStem), 'Interpreter', 'none');
    ylabel('Daily scale');
    xlabel('Date');

    subplot(2, 1, 2);
    plot(weekStartDates(validWeeks), weekScaleValues(validWeeks), 'LineWidth', 1.1);
    grid on;
    title('Weekly mean scaling factors');
    ylabel('Weekly scale');
    xlabel('Week starting');

    scalingFigPath = fullfile(outDir, sprintf('%s_scaling_factors.png', inputStem));
    saveas(scalingFig, scalingFigPath);
    fprintf('  Scaling factor plot saved to %s\n', scalingFigPath);
end

fprintf('\nAll files processed.\n');

%% Local functions --------------------------------------------------------
function reshapedDay = apply_day_rule(dayValues, rule)
% Reassign hourly values while preserving the daily min and max magnitudes.

numHours = numel(dayValues);
hourIdx = 1:numHours;

if isfield(rule, 'charge_hours')
    chargeHours = unique(rule.charge_hours);
else
    chargeHours = [];
end

if isfield(rule, 'discharge_hours')
    dischargeHours = setdiff(unique(rule.discharge_hours), chargeHours, 'stable');
else
    dischargeHours = [];
end

otherHours = setdiff(hourIdx, union(chargeHours, dischargeHours), 'stable');

[~, ascOrder] = sort(dayValues, 'ascend');
[~, descOrder] = sort(dayValues, 'descend');

assigned = false(size(dayValues));
reshapedDay = zeros(size(dayValues));

for k = 1:numel(dischargeHours)
    hour = dischargeHours(k);
    srcIdx = ascOrder(find(~assigned(ascOrder), 1, 'first'));
    reshapedDay(hour) = dayValues(srcIdx);
    assigned(srcIdx) = true;
end

for k = 1:numel(chargeHours)
    hour = chargeHours(k);
    srcIdx = descOrder(find(~assigned(descOrder), 1, 'first'));
    reshapedDay(hour) = dayValues(srcIdx);
    assigned(srcIdx) = true;
end

remainingSrc = hourIdx(~assigned);
remainingValues = dayValues(remainingSrc);
for k = 1:numel(otherHours)
    hour = otherHours(k);
    reshapedDay(hour) = remainingValues(k);
end
end

function scale = compute_daily_scale(actualDay, baseDay)
% Recover the scalar applied to the baseline day using daily energy.

baseEnergy = sum(baseDay);
if abs(baseEnergy) < 1e-12
    if all(abs(actualDay) < 1e-12)
        scale = 0;
    else
        scale = 1;
    end
else
    scale = sum(actualDay) / baseEnergy;
end
end

function defs = local_scenario_definitions()
% Built-in VPP coordination heuristics with preferred charge/discharge bands.

defs = struct();

defs.after_work_evening_bump = struct( ...
    'description', 'Classic evening bump; prioritise 17:00-23:00 charging with light morning discharge.', ...
    'charge_hours', 17:23, ...
    'discharge_hours', 6:8, ...
    'charge_intensity', 1.0, ...
    'discharge_intensity', 0.8 ...
    );

defs.solar_soak_evening_v2g = struct( ...
    'description', 'Midday charging from rooftop solar with evening V2G discharge.', ...
    'charge_hours', 10:16, ...
    'discharge_hours', 18:22, ...
    'charge_intensity', 1.0, ...
    'discharge_intensity', 0.9 ...
    );

defs.night_valley_morning_support = struct( ...
    'description', 'Valley filling overnight (00:00-06:00) plus morning shoulder support.', ...
    'charge_hours', [1:6 7:9], ...
    'discharge_hours', 17:20, ...
    'charge_intensity', 1.0, ...
    'discharge_intensity', 0.85 ...
    );

defs.workplace_daytime = struct( ...
    'description', 'Daytime workplace charging (09:00-17:00) with evening discharge window.', ...
    'charge_hours', 9:17, ...
    'discharge_hours', 18:21, ...
    'charge_intensity', 1.0, ...
    'discharge_intensity', 0.85 ...
    );

defs.peak_clipping = struct( ...
    'description', 'DR-style peak clipping with targeted 17:00-20:00 discharge and nightly recharge.', ...
    'charge_hours', 1:4, ...
    'discharge_hours', 17:20, ...
    'charge_intensity', 1.0, ...
    'discharge_intensity', 0.9 ...
    );

defs.two_hump_commuter = struct( ...
    'description', 'AM/PM commuter peaks (06:00-09:00, 16:00-20:00) with light midday discharge.', ...
    'charge_hours', [6:9 16:20], ...
    'discharge_hours', 11:14, ...
    'charge_intensity', 1.0, ...
    'discharge_intensity', 0.75 ...
    );

defs.pv_firming_ramp = struct( ...
    'description', 'PV firming with 10:00-16:00 charging and ramp support 16:00-20:00 discharge.', ...
    'charge_hours', 10:16, ...
    'discharge_hours', 16:20, ...
    'charge_intensity', 1.0, ...
    'discharge_intensity', 0.95 ...
    );

defs.near_optimal_flattening = struct( ...
    'description', 'Near-optimal daily flattening: broad 08:00-16:00 charging, 18:00-22:00 discharge.', ...
    'charge_hours', 8:16, ...
    'discharge_hours', 18:22, ...
    'charge_intensity', 1.0, ...
    'discharge_intensity', 0.9 ...
    );
end


function fig = plot_weekly_comparison(baseWeek, scenarioWeeks, scenarioNames, baseLabel)
% Visualise the baseline week against each reshaped scenario template.

if nargin < 4 || isempty(baseLabel)
    baseLabel = 'baseline';
end

numScenarios = numel(scenarioNames);
fig = figure('Name', 'EV Profile Weekly Comparison', 'NumberTitle', 'off');

weeks = cell(numScenarios + 1, 1);
titles = cell(numScenarios + 1, 1);

weeks{1} = baseWeek;
titles{1} = baseLabel;

for idx = 1:numScenarios
    scenId = scenarioNames{idx};
    weeks{idx + 1} = scenarioWeeks.(scenId);
    titles{idx + 1} = scenId;
end

for plotIdx = 1:numel(weeks)
    ax = subplot(numScenarios + 1, 1, plotIdx); %#ok<LAXES>
    plot_week(ax, weeks{plotIdx});
    title(ax, titles{plotIdx}, 'Interpreter', 'none');
    ylabel(ax, 'Power (MW)');
    if plotIdx == numel(weeks)
        xlabel(ax, 'Hour of week');
    else
        set(ax, 'XTickLabel', []);
    end
    grid(ax, 'on');
end
end

function plot_week(ax, weekValues)
% Plot a 7x24 matrix as an hourly line trace across the week.

hoursPerDay = size(weekValues, 2);
numDays = size(weekValues, 1);

timeAxis = 0:(hoursPerDay * numDays - 1);
stacked = reshape(weekValues.', [], 1);

plot(ax, timeAxis + 1, stacked, 'LineWidth', 1.2);
axis(ax, 'tight');
end

function validate_energy_preservation(baseWeek, scenarioWeek, scenId)
% Ensure the reshaped charging template preserves the baseline daily energy.

baselineDaily = sum(baseWeek, 2);
scenarioDaily = sum(scenarioWeek, 2);

tolerance = max(1e-9, 1e-9 * max(abs(baselineDaily)));
dailyDiff = scenarioDaily - baselineDaily;

if any(abs(dailyDiff) > tolerance)
    dayIdx = find(abs(dailyDiff) > tolerance);
    error(['Energy preservation check failed for scenario %s on day indices: %s. ' ...
        'Baseline daily MWh: %s | Scenario daily MWh: %s'], scenId, mat2str(dayIdx.'), ...
        mat2str(baselineDaily(dayIdx).'), mat2str(scenarioDaily(dayIdx).'));
end

baselineWeekly = sum(baselineDaily);
scenarioWeekly = sum(scenarioDaily);

if abs(scenarioWeekly - baselineWeekly) > tolerance * numel(baselineDaily)
    error(['Weekly energy mismatch detected for scenario %s. ' ...
        'Baseline week MWh: %.12g | Scenario week MWh: %.12g'], scenId, ...
        baselineWeekly, scenarioWeekly);
end

fprintf('  %s scenario charging energy preserved (daily tolerance %.3g).\n', scenId, tolerance);



end

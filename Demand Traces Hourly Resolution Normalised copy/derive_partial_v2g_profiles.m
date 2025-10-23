%% Derive partial V2G EV fleet traces from pre-generated smart-charging profiles.
% This script locates the "*_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_reshaped"
% folders created by the smart-charging workflow and, nnt for each state, loads the
% saved charging scenarios that act as the starting point for partial V2G
% reshaping.  The first reproducible week (hours 102-269) of each charging
% scenario is decomposed into mobility and flexible components to form the
% requested partial V2G cases (3.1-3.6).  Each derived weekly template is then
% scaled back across the historic trace using the existing daily multipliers so
% that the exported composites retain the original energy profile.
%
% For every processed state the script writes per-scenario composite CSVs, plots
% the baseline charging week versus the partial V2G alternatives, and exports a
% component breakdown figure (V_mobility, V_flex, and composite).  A scaling
% diagnostic plot showing the daily/weekly multipliers used to rebuild the full
% trace is also saved beside the outputs.
%
% Output structure per STATE:
%   <STATE>_partial_v2g/
%       <scenario_suffix>/
%           <STATE>_<scenario_suffix>_mobility_full.csv
%           <STATE>_<scenario_suffix>_flex_full.csv
%           <STATE>_<scenario_suffix>_composite_full.csv
%           <STATE>_<scenario_suffix>_components.png
%       <STATE>_weekly_comparison_partial_v2g.png
%       <STATE>_scaling_factors.png
%
% Usage:
%   Place this script in the directory that contains the
%   "*_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_reshaped" folders and run it
%   from MATLAB.  A "*_partial_v2g" folder will be created beside each reshaped
%   directory with the derived traces and plots.

clear; clc;

scriptPath = mfilename('fullpath');
if isempty(scriptPath)
    scriptDir = pwd;
else
    scriptDir = fileparts(scriptPath);
end

pattern = '*_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_reshaped';
inputDirs = dir(fullfile(scriptDir, pattern));
inputDirs = inputDirs([inputDirs.isdir]);

if isempty(inputDirs)
    error('No directories matching "%s" were found in %s.', pattern, scriptDir);
end

v2gDefs  = local_partial_v2g_definitions();
v2gNames = fieldnames(v2gDefs);

startHour    = 102;            % 1-based hour index for the reference week start
hoursPerDay  = 24;
weekLength   = 7 * hoursPerDay;
baseStartDay = floor((startHour - 1) / hoursPerDay) + 1;
baseHours    = startHour:(startHour + weekLength - 1);

for dirIdx = 1:numel(inputDirs)
    reshapeDirName = inputDirs(dirIdx).name;
    reshapeDirPath = fullfile(scriptDir, reshapeDirName);
    baseStem       = reshapeDirName(1:end - numel('_reshaped'));   % e.g., NSW_RefYear_2023_STEP_CHANGE_POE10_EV_normalised

    fprintf('\nProcessing %s\n', reshapeDirName);

    outDir = fullfile(scriptDir, [baseStem '_partial_v2g']);
    if ~exist(outDir, 'dir'); mkdir(outDir); end

    compositeWeekStruct = struct();
    compositeOrder  = cell(numel(v2gNames), 1);
    compositeTitles = cell(numel(v2gNames), 1);
    baselineWeek    = [];
    baselineLabel   = 'charging baseline';
    scalingInfo     = struct('dayDates', [], 'dailyScales', [], 'weekStartDates', [], 'weekScaleValues', []);

    for scenIdx = 1:numel(v2gNames)
        scenId = v2gNames{scenIdx};
        meta   = v2gDefs.(scenId);

        sourceFile = fullfile(reshapeDirPath, sprintf('%s_%s.csv', baseStem, meta.source_scenario));
        if ~isfile(sourceFile)
            warning('  Source charging profile %s not found for %s. Skipping scenario.', sourceFile, meta.label);
            continue;
        end

        fprintf('  Building %s from %s\n', meta.label, sourceFile);

        data = readtable(sourceFile);
        if width(data) < 27
            error('File %s does not contain the expected 24 hourly columns.', sourceFile);
        end

        % Extract [Year, Month, Day] + 24 hourly cols
        timeCols     = data(:, 1:3);
        hourColNames = data.Properties.VariableNames(4:end);
        values       = data{:, 4:end};          % days x 24

        if size(values, 2) ~= hoursPerDay
            error('Detected %d hourly columns in %s; expected %d.', size(values, 2), sourceFile, hoursPerDay);
        end

        numDays      = size(values, 1);
        hourlySeries = reshape(values.', [], 1);  % vectorised

        if baseHours(end) > numel(hourlySeries)
            error('Reference week (hours %d-%d) exceeds the available data in %s.', baseHours(1), baseHours(end), sourceFile);
        end

        baseWeekVector = hourlySeries(baseHours);
        baseWeek       = reshape(baseWeekVector, hoursPerDay, []).';

        % Recover daily scaling factors relative to baseWeek template
        templateIdxPerDay = mod((1:numDays)' - baseStartDay, 7) + 1;
        dailyScales = zeros(numDays, 1);
        for day = 1:numDays
            baseDay   = baseWeek(templateIdxPerDay(day), :);
            actualDay = values(day, :);
            dailyScales(day) = compute_daily_scale(actualDay, baseDay);
        end

        if isempty(baselineWeek)
            baselineWeek  = baseWeek;
            baselineLabel = sprintf('Charging baseline (%s)', meta.label);
        end

        % Scaling factor diagnostics (daily + weekly)
        dayDates      = datetime(data{:, 1}, data{:, 2}, data{:, 3});
        rawWeekIndex  = floor(((1:numDays)' - baseStartDay) / 7);
        minWeekIndex  = min(rawWeekIndex);
        weekIdxShifted = rawWeekIndex - minWeekIndex + 1;

        if isempty(scalingInfo.dayDates)
            daySerial       = datenum(dayDates);
            weekScaleValues = accumarray(weekIdxShifted, dailyScales, [], @mean, NaN);
            weekStartSerial = accumarray(weekIdxShifted, daySerial,    [], @min,  NaN);
            scalingInfo.dayDates       = dayDates;
            scalingInfo.dailyScales    = dailyScales;
            scalingInfo.weekStartDates = datetime(weekStartSerial, 'ConvertFrom', 'datenum');
            scalingInfo.weekScaleValues = weekScaleValues;
        end

        % Build mobility/flex/composite weekly templates
        mobilityWeek  = zeros(size(baseWeek));
        flexWeek      = zeros(size(baseWeek));
        compositeWeek = zeros(size(baseWeek));

        for dayIdx = 1:size(baseWeek, 1)
            baseChargeDay = baseWeek(dayIdx, :);
            [mobDay, flexDay, compDay] = build_v2g_day(baseChargeDay, meta);
            mobilityWeek(dayIdx,  :) = mobDay;
            flexWeek(dayIdx,      :) = flexDay;
            compositeWeek(dayIdx, :) = compDay;
        end

        % Energy preservation & zero-mean flex (per day)
        validate_v2g_energy(baseWeek, compositeWeek, flexWeek, scenId);

        % Scale weekly templates back across the historic trace
        reshapedValues = zeros(size(values)); % full-length composite
        for day = 1:numDays
            templateIdx = templateIdxPerDay(day);
            s           = dailyScales(day);
            reshapedValues(day, :) = compositeWeek(templateIdx, :) * s;
        end

        % === NEW: per-scenario subfolder and component saves ===
        scenDir = fullfile(outDir, meta.output_suffix);
        if ~exist(scenDir, 'dir'); mkdir(scenDir); end

        % Build full-length mobility and flex with same daily scales
        reshapedMob  = zeros(size(values));
        reshapedFlex = zeros(size(values));
        for day = 1:numDays
            templateIdx = templateIdxPerDay(day);
            s           = dailyScales(day);
            reshapedMob(day,  :) = mobilityWeek(templateIdx,  :) * s;
            reshapedFlex(day, :) = flexWeek(templateIdx,      :) * s;
        end

        % Sanity: composite ≈ mobility + flex
        maxErr = max(abs((reshapedMob + reshapedFlex) - reshapedValues), [], 'all');
        if maxErr > 1e-8
            warning('Composite != Mobility+Flex after scaling (max err = %.3g)', maxErr);
        end

        % Write full-length CSVs for all three layers into the scenario folder
        outComposite = [timeCols, array2table(reshapedValues, 'VariableNames', hourColNames)];
        outMobility  = [timeCols, array2table(reshapedMob,     'VariableNames', hourColNames)];
        outFlex      = [timeCols, array2table(reshapedFlex,    'VariableNames', hourColNames)];

        writetable(outComposite, fullfile(scenDir, sprintf('%s_%s_composite_full.csv', baseStem, meta.output_suffix)));
        writetable(outMobility,  fullfile(scenDir, sprintf('%s_%s_mobility_full.csv',  baseStem, meta.output_suffix)));
        writetable(outFlex,      fullfile(scenDir, sprintf('%s_%s_flex_full.csv',      baseStem, meta.output_suffix)));
        fprintf('  %s: mobility_full / flex_full / composite_full written in %s\n', meta.label, scenDir);

        % Save component plot into the same scenario folder
        componentFig = plot_component_week(meta, baseWeek, mobilityWeek, flexWeek, compositeWeek);
        componentFigPath = fullfile(scenDir, sprintf('%s_%s_components.png', baseStem, meta.output_suffix));
        saveas(componentFig, componentFigPath);
        fprintf('  Component plot saved to %s\n', componentFigPath);
        close(componentFig);

        % Keep references for the comparison plot
        fieldName = matlab.lang.makeValidName(meta.output_suffix);
        compositeWeekStruct.(fieldName) = compositeWeek;
        compositeOrder{scenIdx}  = fieldName;
        compositeTitles{scenIdx} = meta.label;

        % === (Optional) also dump the 7×24 weekly templates only (no scaling) ===
        % colNames24 = compose('H%02d', 1:24);
        % writetable(array2table(baseWeek,      'VariableNames', colNames24), fullfile(scenDir, sprintf('%s_%s_baseline_week.csv',  baseStem, meta.output_suffix)));
        % writetable(array2table(mobilityWeek,  'VariableNames', colNames24), fullfile(scenDir, sprintf('%s_%s_mobility_week.csv',  baseStem, meta.output_suffix)));
        % writetable(array2table(flexWeek,      'VariableNames', colNames24), fullfile(scenDir, sprintf('%s_%s_flex_week.csv',      baseStem, meta.output_suffix)));
        % writetable(array2table(compositeWeek, 'VariableNames', colNames24), fullfile(scenDir, sprintf('%s_%s_composite_week.csv', baseStem, meta.output_suffix)));
    end

    % Comparison plot across scenarios (weekly templates)
    validMask = ~cellfun(@isempty, compositeOrder);
    compositeOrder  = compositeOrder(validMask);
    compositeTitles = compositeTitles(validMask);
    if isempty(baselineWeek) || isempty(compositeOrder)
        warning('  No partial V2G scenarios were generated for %s. Skipping comparison plot.', baseStem);
    else
        comparisonFig = plot_weekly_comparison(baselineWeek, compositeWeekStruct, compositeOrder, baselineLabel, compositeTitles);
        sgtitle(comparisonFig, sprintf('%s partial V2G weekly comparison', baseStem), 'Interpreter', 'none');
        comparisonPath = fullfile(outDir, sprintf('%s_weekly_comparison_partial_v2g.png', baseStem));
        saveas(comparisonFig, comparisonPath);
        fprintf('  Weekly comparison plot saved to %s\n', comparisonPath);
        close(comparisonFig);
    end

    % Scaling factor diagnostic for the state
    if ~isempty(scalingInfo.dayDates)
        validWeeks = ~isnan(scalingInfo.weekScaleValues) & ~isnat(scalingInfo.weekStartDates);
        scalingFig = figure('Name', 'Historic scaling factors', 'NumberTitle', 'off');

        subplot(2, 1, 1);
        plot(scalingInfo.dayDates, scalingInfo.dailyScales, 'LineWidth', 1.1);
        grid on;
        title(sprintf('%s daily scaling factors', baseStem), 'Interpreter', 'none');
        ylabel('Daily scale'); xlabel('Date');

        subplot(2, 1, 2);
        plot(scalingInfo.weekStartDates(validWeeks), scalingInfo.weekScaleValues(validWeeks), 'LineWidth', 1.1);
        grid on;
        title('Weekly mean scaling factors');
        ylabel('Weekly scale'); xlabel('Week starting');

        scalingFigPath = fullfile(outDir, sprintf('%s_scaling_factors.png', baseStem));
        saveas(scalingFig, scalingFigPath);
        fprintf('  Scaling factor plot saved to %s\n', scalingFigPath);
        close(scalingFig);
    end
end

fprintf('\nAll files processed for partial V2G scenarios.\n');

%% --------------------------- Local functions ----------------------------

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

function [mobilityDay, flexDay, compositeDay] = build_v2g_day(baseDay, meta)
% Decompose the charging-only base day into mobility and flexible layers and
% construct a partial V2G composite trace.

numHours   = numel(baseDay);
baseEnergy = sum(baseDay);

if baseEnergy <= 0
    mobilityDay  = zeros(size(baseDay));
    flexDay      = zeros(size(baseDay));
    compositeDay = zeros(size(baseDay));
    return;
end

% Mobility blend toward uniform (keeps daily energy)
blend = 0;
if isfield(meta, 'mobility_blend') && ~isempty(meta.mobility_blend)
    blend = max(0, min(1, meta.mobility_blend));
end
uniformProfile = ones(1, numHours) * (baseEnergy / numHours);
mobilityDay    = (1 - blend) * baseDay + blend * uniformProfile;

% Flexible layer energy (zero-mean over the day)
flexFraction = 0.0;
if isfield(meta, 'flex_energy_fraction') && ~isempty(meta.flex_energy_fraction)
    flexFraction = max(0, min(0.9, meta.flex_energy_fraction));
end
flexEnergy = flexFraction * baseEnergy;
flexDay    = zeros(size(baseDay));
if flexEnergy <= 0
    compositeDay = mobilityDay;
    return;
end

% Hour sets for charge/discharge allocation
chargeHours    = get_hour_set(meta, 'flex_charge_hours',    numHours, baseDay > 0);
dischargeHours = get_hour_set(meta, 'flex_discharge_hours', numHours, true(1, numHours));

% Allocate positive flex into chargeHours ∝ baseDay there
posWeights = baseDay(chargeHours); if all(posWeights <= 0), posWeights = ones(size(posWeights)); end
posWeights = posWeights / sum(posWeights);
posAlloc   = flexEnergy * posWeights;

% Allocate negative flex (export) into dischargeHours ∝ mobilityDay there
negWeights = mobilityDay(dischargeHours); if all(negWeights <= 0), negWeights = ones(size(negWeights)); end
negWeights = negWeights / sum(negWeights);
negAlloc   = -flexEnergy * negWeights;

% Optional discharge bias weights
if isfield(meta, 'discharge_bias') && ~isempty(meta.discharge_bias)
    negAlloc = apply_bias(negAlloc, meta.discharge_bias);
end

% Enforce hourly charge/export limits relative to baseDay peak
scaleFactor = 1.0;
if isfield(meta, 'max_charge_ratio') && ~isempty(meta.max_charge_ratio)
    chargeLimit = meta.max_charge_ratio * max(baseDay);
    if chargeLimit > 0
        for idx = 1:numel(chargeHours)
            h = chargeHours(idx);
            if posAlloc(idx) > 0
                allowed = chargeLimit - mobilityDay(h);
                if allowed <= 0, scaleFactor = 0; break; end
                scaleFactor = min(scaleFactor, allowed / posAlloc(idx));
            end
        end
    end
end
if scaleFactor > 0 && isfield(meta, 'max_export_ratio') && ~isempty(meta.max_export_ratio)
    maxBase     = max(baseDay);
    exportLimit = -meta.max_export_ratio * maxBase;
    for idx = 1:numel(dischargeHours)
        h = dischargeHours(idx);
        if negAlloc(idx) < 0
            allowedMagnitude = mobilityDay(h) - exportLimit;
            if allowedMagnitude <= 0, scaleFactor = 0; break; end
            scaleFactor = min(scaleFactor, allowedMagnitude / abs(negAlloc(idx)));
        end
    end
end

posAlloc = posAlloc * scaleFactor;
negAlloc = negAlloc * scaleFactor;

% Write flex day
flexDay(chargeHours)    = flexDay(chargeHours)    + posAlloc;
flexDay(dischargeHours) = flexDay(dischargeHours) + negAlloc;

% Make flex zero-mean (energy neutral)
imbalance = sum(flexDay);
if abs(imbalance) > 1e-9
    if ~isempty(dischargeHours)
        correction = imbalance / numel(dischargeHours);
        flexDay(dischargeHours) = flexDay(dischargeHours) - correction;
    else
        correction = imbalance / numel(chargeHours);
        flexDay(chargeHours) = flexDay(chargeHours) - correction;
    end
end

% Composite
compositeDay = mobilityDay + flexDay;
end

function hours = get_hour_set(meta, fieldName, numHours, defaultMask)
if isfield(meta, fieldName) && ~isempty(meta.(fieldName))
    hours = unique(meta.(fieldName));
else
    mask = false(1, numHours);
    if numel(defaultMask) == numHours
        mask = logical(defaultMask);
    end
    if any(mask)
        hours = find(mask);
    else
        hours = 1:numHours;
    end
end
end

function values = apply_bias(values, biasStruct)
if ~isstruct(biasStruct), return; end
if isfield(biasStruct, 'weights') && ~isempty(biasStruct.weights)
    weights = biasStruct.weights(:)';
    if numel(weights) == numel(values)
        originalSum = sum(values);
        values      = values .* weights;
        weightSum   = sum(values);
        if abs(weightSum) > 1e-12
            values = values * (originalSum / weightSum);
        end
    end
end
end

function fig = plot_component_week(meta, baseWeek, mobilityWeek, flexWeek, compositeWeek)
fig = figure('Name', [meta.label ' components'], 'NumberTitle', 'off');

subplot(4,1,1);
plot_week(gca, baseWeek);
title(sprintf('%s charging template', meta.label), 'Interpreter', 'none');
ylabel('MW'); grid on;

subplot(4,1,2);
plot_week(gca, mobilityWeek);
title(sprintf('%s V_{mobility}', meta.label), 'Interpreter', 'none');
ylabel('MW'); grid on;

subplot(4,1,3);
plot_week(gca, flexWeek);
title('V_{flex} (zero-mean)', 'Interpreter', 'tex');
ylabel('MW'); grid on;

subplot(4,1,4);
plot_week(gca, compositeWeek);
title('Composite partial V2G', 'Interpreter', 'none');
ylabel('MW'); xlabel('Hour of week'); grid on;
end

function fig = plot_weekly_comparison(baseWeek, scenarioWeeks, scenarioNames, baseLabel, scenarioTitles)
if nargin < 4 || isempty(baseLabel)
    baseLabel = 'baseline';
end
if nargin < 5 || isempty(scenarioTitles)
    scenarioTitles = scenarioNames;
end

numScenarios = numel(scenarioNames);
fig = figure('Name', 'Partial V2G Weekly Comparison', 'NumberTitle', 'off');

weeks  = cell(numScenarios + 1, 1);
titles = cell(numScenarios + 1, 1);

% Use plain char/cellstr throughout for broad MATLAB compatibility
if isstring(baseLabel), baseLabel = char(baseLabel); end

weeks{1}  = baseWeek;
titles{1} = baseLabel;

for idx = 1:numScenarios
    scenId = scenarioNames{idx};
    weeks{idx + 1} = scenarioWeeks.(scenId);

    % Prefer provided scenario title if present; else fall back to the id
    thisTitle = scenId;
    if idx <= numel(scenarioTitles) && ~isempty(scenarioTitles{idx})
        thisTitle = scenarioTitles{idx};
    end
    if isstring(thisTitle)
        thisTitle = char(thisTitle);
    end
    titles{idx + 1} = thisTitle;
end

for plotIdx = 1:numel(weeks)
    ax = subplot(numScenarios + 1, 1, plotIdx);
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
hoursPerDay = size(weekValues, 2);
numDays     = size(weekValues, 1);
stacked     = reshape(weekValues.', [], 1);
timeAxis    = 1:(hoursPerDay * numDays);
plot(ax, timeAxis, stacked, 'LineWidth', 1.2);
axis(ax, 'tight');
end

function validate_v2g_energy(baseWeek, compositeWeek, flexWeek, scenId)
baselineDaily = sum(baseWeek,     2);
scenarioDaily = sum(compositeWeek,2);
flexDaily     = sum(flexWeek,     2);

baseTol = max(1e-9, 1e-9 * max(abs(baselineDaily)));
if any(abs(scenarioDaily - baselineDaily) > baseTol)
    idx = find(abs(scenarioDaily - baselineDaily) > baseTol);
    error(['Energy preservation failed for partial V2G scenario ' scenId ...
        ' on day indices ' mat2str(idx.')]);
end

if any(abs(flexDaily) > baseTol)
    idx = find(abs(flexDaily) > baseTol);
    warning('Flex layer for %s deviates from zero mean on days %s (|sum|>%.3g).', ...
        scenId, mat2str(idx.'), baseTol);
end
end

function defs = local_partial_v2g_definitions()
defs = struct();

defs.solar_soak_evening_v2g = struct( ...
    'label', '3.1 Solar soak evening V2G', ...
    'output_suffix', '3p1_solar_soak_evening_v2g', ...
    'source_scenario', 'solar_soak_evening_v2g', ...
    'flex_energy_fraction', 0.28, ...
    'mobility_blend', 0.35, ...
    'flex_charge_hours', 10:16, ...
    'flex_discharge_hours', 18:22, ...
    'max_charge_ratio', 1.6, ...
    'max_export_ratio', 1.2 ...
    );

defs.peak_clipping = struct( ...
    'label', '3.2 Peak clipping', ...
    'output_suffix', '3p2_peak_clipping', ...
    'source_scenario', 'peak_clipping', ...
    'flex_energy_fraction', 0.24, ...
    'mobility_blend', 0.25, ...
    'flex_charge_hours', 1:6, ...
    'flex_discharge_hours', 17:20, ...
    'max_charge_ratio', 1.4, ...
    'max_export_ratio', 1.15 ...
    );

defs.pv_firming_ramp = struct( ...
    'label', '3.3 PV firming ramp', ...
    'output_suffix', '3p3_pv_firming_ramp', ...
    'source_scenario', 'pv_firming_ramp', ...
    'flex_energy_fraction', 0.22, ...
    'mobility_blend', 0.3, ...
    'flex_charge_hours', 10:16, ...
    'flex_discharge_hours', 16:20, ...
    'max_charge_ratio', 1.5, ...
    'max_export_ratio', 1.1 ...
    );

defs.workplace_daytime_evening_discharge = struct( ...
    'label', '3.4 Workplace day + evening discharge', ...
    'output_suffix', '3p4_workplace_day_evening_discharge', ...
    'source_scenario', 'workplace_daytime', ...
    'flex_energy_fraction', 0.26, ...
    'mobility_blend', 0.25, ...
    'flex_charge_hours', 9:17, ...
    'flex_discharge_hours', 18:22, ...
    'max_charge_ratio', 1.45, ...
    'max_export_ratio', 1.15 ...
    );

defs.night_valley_small_morning_discharge = struct( ...
    'label', '3.5 Night valley + AM discharge', ...
    'output_suffix', '3p5_night_valley_morning_discharge', ...
    'source_scenario', 'night_valley_morning_support', ...
    'flex_energy_fraction', 0.18, ...
    'mobility_blend', 0.2, ...
    'flex_charge_hours', [1:6 7:9], ...
    'flex_discharge_hours', 6:8, ...
    'max_charge_ratio', 1.35, ...
    'max_export_ratio', 0.9, ...
    'discharge_bias', struct('weights', [0.6 0.4 0.2]) ...
    );

defs.near_optimal_flattening = struct( ...
    'label', '3.6 Near-optimal flattening', ...
    'output_suffix', '3p6_near_optimal_flattening', ...
    'source_scenario', 'near_optimal_flattening', ...
    'flex_energy_fraction', 0.3, ...
    'mobility_blend', 0.4, ...
    'flex_charge_hours', 8:16, ...
    'flex_discharge_hours', 18:23, ...
    'max_charge_ratio', 1.55, ...
    'max_export_ratio', 1.2 ...
    );
end

%% Derive partial V2G EV fleet traces for EVERY STATE from smart-charging profiles,
%  and scale Vflex by hourly availability (from availability_full.csv).
%
% For each state folder "*_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_reshaped":
%   - Build per-scenario weekly templates (mobility, flex, composite)
%   - Rebuild full-length series using daily multipliers
%   - Save per-scenario CSVs in subfolders:
%       <STATE>_partial_v2g/<scenario_suffix>/
%         <STATE>_<scenario_suffix>_mobility_full.csv
%         <STATE>_<scenario_suffix>_flex_full.csv
%         <STATE>_<scenario_suffix>_composite_full.csv
%         <STATE>_<scenario_suffix>_Vflex_scaled_100.csv
%         <STATE>_<scenario_suffix>_Vflex_scaled_75.csv
%         <STATE>_<scenario_suffix>_Vflex_scaled_50.csv
%         <STATE>_<scenario_suffix>_components.png   (now includes Vflex_scaled_100)
%   - Save per-state comparison and scaling plots beside the scenario folders.
%
% Alignment of availability:
%   - Read availability_full.csv (ignore first header row); use 'value' (len 8760).
%   - Compute a fiscal hour-of-year index for each (date,hour) in the charging files
%     with the fiscal year starting on 1 July. Map to availability_full.value(hoy).
%
% Usage:
%   Place this script next to the "*_..._reshaped" folders and the availability_full.csv, then run.

%% Derive partial V2G EV fleet traces for EVERY STATE from smart-charging profiles,
%  and scale Vflex by hourly availability (from availability_full.csv).
%
% For each state folder "*_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_reshaped":
%   - Build per-scenario weekly templates (mobility, flex, composite)
%   - Rebuild full-length series using daily multipliers
%   - Save per-scenario CSVs in subfolders:
%       <STATE>_partial_v2g/<scenario_suffix>/
%         <STATE>_<scenario_suffix>_mobility_full.csv
%         <STATE>_<scenario_suffix>_flex_full.csv
%         <STATE>_<scenario_suffix>_composite_full.csv
%         <STATE>_<scenario_suffix>_Vflex_scaled_100.csv
%         <STATE>_<scenario_suffix>_Vflex_scaled_75.csv
%         <STATE>_<scenario_suffix>_Vflex_scaled_50.csv
%         <STATE>_<scenario_suffix>_components.png   (now includes Vflex_scaled_100)
%   - Save per-state comparison and scaling plots beside the scenario folders.
%
% Alignment of availability:
%   - Read availability_full.csv; use its 'value' column (fraction 0–1).
%   - Compute a fiscal hour-of-year index (1 July = hour 1) to map each
%     (Year,Month,Day,Hour) in charging files to the correct availability value.
%
% Usage:
%   Place this script next to the "*_..._reshaped" folders and the availability_full.csv, then run.


%% Derive partial V2G EV fleet traces for EVERY STATE from smart-charging profiles,
%  and scale Vflex by hourly availability (from availability_full.csv).
%
% For each state folder "*_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_reshaped":
%   - Build per-scenario weekly templates (mobility, flex, composite)
%   - Rebuild full-length series using daily multipliers
%   - Save per-scenario CSVs in subfolders:
%       <STATE>_partial_v2g/<scenario_suffix>/
%         <STATE>_<scenario_suffix>_mobility_full.csv
%         <STATE>_<scenario_suffix>_flex_full.csv
%         <STATE>_<scenario_suffix>_composite_full.csv
%         <STATE>_<scenario_suffix>_Vflex_scaled_100.csv
%         <STATE>_<scenario_suffix>_Vflex_scaled_75.csv
%         <STATE>_<scenario_suffix>_Vflex_scaled_50.csv
%         <STATE>_<scenario_suffix>_components.png   (now includes Vflex_scaled_100)
%   - Save per-state comparison and scaling plots beside the scenario folders.
%
% Alignment of availability:
%   - Read availability_full.csv; use its 'value' column (fraction 0–1).
%   - Compute a fiscal hour-of-year index (1 July = hour 1) to map each
%     (Year,Month,Day,Hour) in charging files to the correct availability value.
%
% Usage:
%   Place this script next to the "*_..._reshaped" folders and the availability_full.csv, then run.

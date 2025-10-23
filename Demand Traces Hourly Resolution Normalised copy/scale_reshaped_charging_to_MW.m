function scale_reshaped_charging_to_MW()
% Scale coordinated-charging profiles (normalised) to MW using a
% per-state "Allocated (MW)" factor (provided below).
%
% Run this FROM the folder:
%   "Demand Traces Hourly Resolution Normalised copy"
%
% For each state folder:
%   {STATE}_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_reshapedCharging/
% read each scenario:
%   {STATE}_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_{scenario}.csv
% and write scaled MW CSV:
%   {STATE}_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_{scenario}_MW.csv

clc;  root = pwd;

% ---------- YOUR per-state Allocated (MW) factors ----------
allocMW = containers.Map( ...
  {'NSW','QLD','SA','TAS','VIC'}, ...
  [63925, 42986, 12070, 1416, 51603] );

% Find *reshapedCharging* folders for all states
stateDirs = dir(fullfile(root, '*_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_reshapedCharging'));
stateDirs = stateDirs([stateDirs.isdir]);
assert(~isempty(stateDirs), 'No "*_EV_normalised_reshapedCharging" folders found under: %s', root);

for sd = 1:numel(stateDirs)
    statePath = fullfile(stateDirs(sd).folder, stateDirs(sd).name);

    % Parse the {STATE} token (e.g., NSW, QLD, VIC, SA, TAS)
    tok = regexp(stateDirs(sd).name, '^([A-Z]{2,3})_RefYear_2023_', 'tokens', 'once');
    if isempty(tok)
        warning('Skip (cannot parse state) -> %s', stateDirs(sd).name);
        continue;
    end
    state = tok{1};

    if ~isKey(allocMW, state)
        warning('[%s] No Allocated(MW) factor provided. Skipping state folder: %s', state, statePath);
        continue;
    end
    scaleMW = allocMW(state);
    fprintf('[%s] Using Allocated(MW) factor = %.6g MW\n', state, scaleMW);

    % Process every normalised scenario CSV in the reshapedCharging folder
    scenCSVs = dir(fullfile(statePath, sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_*.csv', state)));
    if isempty(scenCSVs)
        warning('[%s] No scenario CSVs found in: %s', state, statePath);
        continue;
    end

    for i = 1:numel(scenCSVs)
        inCsv  = fullfile(scenCSVs(i).folder, scenCSVs(i).name);

        % Extract scenario token from filename:
        % {STATE}_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_{SCENARIO}.csv
        pat = sprintf('^%s_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_(.*)\\.csv$', state);
        m = regexp(scenCSVs(i).name, pat, 'tokens', 'once');
        if isempty(m)
            fprintf('  [skip] Does not match scenario pattern: %s\n', scenCSVs(i).name);
            continue;
        end
        scenario = m{1};

        % --- Read the normalised scenario (YEAR,MONTH,DAY + 24 hourly cols)
        Tn = read_table_norm(inCsv);
        nCols = 4:min(27, width(Tn));

        % --- Scale to MW using per-state Allocated(MW) factor
        Tmw = Tn;
        Tmw{:, nCols(1:24)} = Tn{:, nCols(1:24)} * scaleMW;

        % --- Output filename (MW)
        outCsv = fullfile(statePath, ...
            sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_%s_MW.csv', state, scenario));
        writetable(Tmw, outCsv);
        fprintf('  [+] %s\n', outCsv);
    end
end

fprintf('\nAll done.\n');
end

% -------------------- Helpers --------------------
function T = read_table_norm(fp)
% Read a normalised table: YEAR,MONTH,DAY + 24 hourly columns.
% Trim any leading junk rows:
% - bad date (NaN/<=0/non-integer)
% - OR an out-of-range "scaling factor" row where |values| > 1 in hour cols
% - OR full-zero hour row
    T = readtable(fp);
    if width(T) < 27
        error('Expected YEAR,MONTH,DAY + 24 hours (>=27 cols): %s', fp);
    end
    T.Properties.VariableNames(1:3) = {'YEAR','MONTH','DAY'};
    dataCols = 4:min(27, width(T));
    while height(T) >= 1
        y = T{1,1}; m = T{1,2}; d = T{1,3};
        badDate = any(isnan([y m d])) || any([y m d] <= 0) || any(abs([y m d] - round([y m d])) > 1e-9);
        rowHours   = T{1, dataCols(1:24)};
        allZero    = all(rowHours == 0 | isnan(rowHours));
        outOfRange = max(abs(rowHours), [], 'all', 'omitnan') > 1;
        if ~(badDate || allZero || outOfRange), break; end
        T(1,:) = [];
        fprintf('  [trim] Dropped leading junk row in: %s\n', fp);
    end
end

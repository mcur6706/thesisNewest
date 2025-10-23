function scale_vflex_with_availability()
% SCALE_VFLEX_WITH_AVAILABILITY
% Recursively finds every "*_partial_v2g/<scenario>/*_flex_full.csv", and for each:
%   - Reads hourly availability from availability_full.csv (header present; uses 'value' column)
%   - Maps each (Y,M,D,h) to fiscal hour-of-year (1..8760) with FY starting on 1 July
%   - Writes:
%       *_Vflex_scaled_100.csv   (Vflex .* availability)
%       *_Vflex_scaled_75.csv    (Vflex .* availability * 0.75)
%       *_Vflex_scaled_50.csv    (Vflex .* availability * 0.50)
%
% Run this script from the directory that contains:
%   - availability_full.csv
%   - <STATE>_RefYear_..._normalised_partial_v2g/ (one or more state folders)

    clc;

    %% --- Locate working directory
    scriptPath = mfilename('fullpath');
    if isempty(scriptPath)
        ROOT = pwd;
    else
        ROOT = fileparts(scriptPath);
    end
    fprintf('Root directory: %s\n', ROOT);

    %% --- Load availability (header present; use "value" column)
    availFile = fullfile(ROOT, 'availability_full.csv');
    assert(isfile(availFile), 'Missing availability_full.csv at %s', availFile);

    A = readtable(availFile, 'VariableNamingRule','preserve', 'DatetimeType','datetime');
    avalNames = lower(regexprep(A.Properties.VariableNames, '\s+', ''));
    valIdx = find(strcmp(avalNames,'value'), 1);
    assert(~isempty(valIdx), 'availability_full.csv must contain a "value" column.');

    availability = A{:, valIdx};
    assert(isnumeric(availability) && isvector(availability), '"value" must be a numeric vector.');
    if numel(availability) < 8760
        error('availability_full.csv has %d rows; need at least 8760.', numel(availability));
    end
    availability = availability(:);
    availability = availability(1:8760);  % enforce 1 Jul → 1 Jul (8760 hours)

    %% --- Find all "*_partial_v2g" state folders
    stateDirs = dir(fullfile(ROOT, '*_partial_v2g'));
    stateDirs = stateDirs([stateDirs.isdir]);
    if isempty(stateDirs)
        warning('No "*_partial_v2g" folders found under %s', ROOT);
        return;
    end

    totalFlexFiles = 0;
    for s = 1:numel(stateDirs)
        statePath = fullfile(stateDirs(s).folder, stateDirs(s).name);
        fprintf('\nSTATE: %s\n', statePath);

        % Find scenario subfolders
        scenDirs = dir(statePath);
        scenDirs = scenDirs([scenDirs.isdir]);
        scenDirs = scenDirs(~ismember({scenDirs.name},{'.','..'}));

        for j = 1:numel(scenDirs)
            scenPath = fullfile(scenDirs(j).folder, scenDirs(j).name);

            % Find any *_flex_full.csv in this scenario folder
            flexFiles = dir(fullfile(scenPath, '*_flex_full.csv'));
            if isempty(flexFiles)
                continue;
            end

            for k = 1:numel(flexFiles)
                inPath = fullfile(flexFiles(k).folder, flexFiles(k).name);
                fprintf('  Processing: %s\n', inPath);
                totalFlexFiles = totalFlexFiles + 1;

                try
                    process_one_flex(inPath, availability);
                catch ME
                    warning('    FAILED: %s\n      %s', inPath, ME.message);
                end
            end
        end
    end

    fprintf('\nDone. Processed %d flex_full file(s).\n', totalFlexFiles);
end


%% ======================= Helpers =========================================

function process_one_flex(inPath, availability)
% Read a single *_flex_full.csv, scale by availability, and write outputs.

    HOURS_PER_DAY = 24;

    % Read table (expected Var1..Var27)
    T = readtable(inPath, 'VariableNamingRule','preserve');
    if width(T) < 27
        error('File has %d columns; expected at least 27 (Var1..Var27).', width(T));
    end

    % Extract Y/M/D and 24 hourly columns
    timeCols = T(:, 1:3);          % Var1, Var2, Var3
    values   = T{:, 4:27};         % Var4..Var27 (24 hours)
    [timeCols, values] = coerce_and_clean_time(timeCols, values);

    if size(values, 2) ~= HOURS_PER_DAY
        error('Hourly width is %d; expected 24.', size(values, 2));
    end

    % Build availability matrix aligned to Y/M/D rows
    availMatrix = build_availability_matrix(timeCols, HOURS_PER_DAY, availability);

    % Scale variants
    V100 = values .* availMatrix;
    V75  = V100 * 0.75;
    V50  = V100 * 0.50;

    % Preserve the original hourly column names if present
    hourVarNames = T.Properties.VariableNames(4:27);
    if numel(hourVarNames) ~= HOURS_PER_DAY
        hourVarNames = arrayfun(@(h) sprintf('Var%d', 3+h), 1:HOURS_PER_DAY, 'UniformOutput', false);
    end

    % Compose outputs
    out100 = [timeCols, array2table(V100, 'VariableNames', hourVarNames)];
    out75  = [timeCols, array2table(V75,  'VariableNames', hourVarNames)];
    out50  = [timeCols, array2table(V50,  'VariableNames', hourVarNames)];

    % Write next to input, replacing "_flex_full" in filename
    [folder, base, ~] = fileparts(inPath);
    stem = regexprep(base, '_flex_full$', '');

    out100Path = fullfile(folder, [stem '_Vflex_scaled_100.csv']);
    out75Path  = fullfile(folder, [stem '_Vflex_scaled_75.csv']);
    out50Path  = fullfile(folder, [stem '_Vflex_scaled_50.csv']);

    writetable(out100, out100Path);
    writetable(out75,  out75Path);
    writetable(out50,  out50Path);

    fprintf('    Saved:\n      %s\n      %s\n      %s\n', out100Path, out75Path, out50Path);
end


function [timeColsOut, valuesOut] = coerce_and_clean_time(timeColsIn, valuesIn)
% Coerce Var1..Var3 to numeric Y/M/D and drop invalid rows (e.g., stray header lines).

    Y = str2double(string(timeColsIn{:,1}));
    M = str2double(string(timeColsIn{:,2}));
    D = str2double(string(timeColsIn{:,3}));

    valid = isfinite(Y) & isfinite(M) & isfinite(D) & ...
            (M >= 1 & M <= 12) & (D >= 1 & D <= 31);

    if ~any(valid)
        error('No valid Year/Month/Day rows found in flex file (columns Var1..Var3).');
    end

    dropped = find(~valid);
    if ~isempty(dropped)
        warning('      Dropped %d invalid Y/M/D row(s) (e.g., row %d).', numel(dropped), dropped(1));
    end

    timeColsOut = table(Y(valid), M(valid), D(valid), ...
        'VariableNames', timeColsIn.Properties.VariableNames(1:3));
    valuesOut   = valuesIn(valid, :);
end


function availMatrix = build_availability_matrix(timeCols, HOURS_PER_DAY, availability)
% Map each (Y,M,D,h) to a fiscal hour-of-year (1..8760) where FY starts on 1 July.

    numDays = height(timeCols);
    availMatrix = nan(numDays, HOURS_PER_DAY);

    Y = double(timeCols{:,1});
    M = double(timeCols{:,2});
    D = double(timeCols{:,3});

    for i = 1:numDays
        Yi = Y(i); Mi = M(i); Di = D(i);

        % Map Feb 29 → Feb 28 to keep 8760-hour model consistent
        if Mi == 2 && Di == 29
            Di = 28;
        end

        % Fiscal year anchor (1 July)
        fy = Yi - (Mi < 7);                 % if Jan..Jun, FY is previous calendar year
        fyStart = datetime(fy,7,1,0,0,0);

        baseDate = datetime(Yi,Mi,Di,0,0,0);
        if isnat(baseDate)
            error('Invalid date encountered: row %d → Y=%g M=%g D=%g', i, Yi, Mi, Di);
        end

        for h = 1:HOURS_PER_DAY
            ts = baseDate + hours(h-1);

            % guard rare case crossing anchor (late June)
            if ts < fyStart
                fyStart = datetime(year(fyStart)-1,7,1,0,0,0);
            end

            fh  = hours(ts - fyStart) + 1;       % double
            idx = floor(mod(fh-1, 8760)) + 1;    % integer in [1..8760]
            availMatrix(i,h) = availability(idx);
        end
    end
end

%% 

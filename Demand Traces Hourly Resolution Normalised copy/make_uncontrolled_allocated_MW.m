function make_uncontrolled_allocated_MW()
% Multiply each state's uncontrolled EV_normalised trace by Allocated(MW)
% and save a single MW CSV in a new {STATE}_uncontrolled folder.
%
% Expects (in the current folder):
%   {STATE}_RefYear_2023_STEP_CHANGE_POE10_EV_normalised.csv
%
% Writes:
%   {STATE}_uncontrolled/{STATE}_uncontrolled_EV_MW.csv

clc; root = pwd;

% ---- Allocated (MW) per state (sum = 172,000 MW) ----
allocMW = containers.Map( ...
  {'NSW','QLD','SA','TAS','VIC'}, ...
  [63925, 42986, 12070, 1416, 51603] );

% Patterns to look for (file-first, then a same-named folder fallback)
filePat = '*_RefYear_2023_STEP_CHANGE_POE10_EV_normalised.csv';
folderPat = '*_RefYear_2023_STEP_CHANGE_POE10_EV_normalised';

candidates = dir(fullfile(root, filePat));
if isempty(candidates)
    % fallback: some projects store the CSV inside a same-named folder
    folders = dir(fullfile(root, folderPat));
    folders = folders([folders.isdir]);
    for f = 1:numel(folders)
        inner = dir(fullfile(folders(f).folder, folders(f).name, '*.csv'));
        candidates = [candidates; inner]; %#ok<AGROW>
    end
end

assert(~isempty(candidates), 'No EV_normalised uncontrolled CSVs found.');

for i = 1:numel(candidates)
    inPath = fullfile(candidates(i).folder, candidates(i).name);

    % Parse STATE token (NSW/QLD/VIC/SA/TAS)
    % Works whether we matched the file directly or via subfolder search
    m = regexp(candidates(i).name, '^([A-Z]{2,3})_RefYear_2023_', 'tokens', 'once');
    if isempty(m)
        warning('Skip (cannot parse STATE) -> %s', candidates(i).name);
        continue;
    end
    STATE = m{1};

    if ~isKey(allocMW, STATE)
        warning('[%s] No Allocated(MW) configured. Skipping.', STATE);
        continue;
    end
    scaleMW = allocMW(STATE);

    % Read normalised table (YEAR,MONTH,DAY + 24 hourly cols)
    Tn = read_table_norm(inPath);
    dataCols = 4:min(27, width(Tn));

    % Scale to MW
    Tmw = Tn;
    Tmw{:, dataCols(1:24)} = Tn{:, dataCols(1:24)} * scaleMW;

    % Ensure output folder exists: {STATE}_uncontrolled
    outDir = fullfile(root, sprintf('%s_uncontrolled', STATE));
    if ~exist(outDir, 'dir'), mkdir(outDir); end

    % Output filename
    outCsv = fullfile(outDir, sprintf('%s_uncontrolled_EV_MW.csv', STATE));
    writetable(Tmw, outCsv);
    fprintf('[%s] Wrote %s (scale = %.0f MW)\n', STATE, outCsv, scaleMW);
end

fprintf('\nAll done.\n');
end

% -------------------- Helper --------------------
function T = read_table_norm(fp)
% Read a normalised table: YEAR,MONTH,DAY + 24 hourly columns.
% Trim leading junk rows (bad dates, all-zero hour rows, or |val|>1 rows).
    T = readtable(fp);
    if width(T) < 27
        error('Expected YEAR,MONTH,DAY + 24 hours (>=27 cols): %s', fp);
    end
    T.Properties.VariableNames(1:3) = {'YEAR','MONTH','DAY'};
    dataCols = 4:min(27, width(T));
    while height(T) >= 1
        y = T{1,1}; m = T{1,2}; d = T{1,3};
        badDate  = any(isnan([y m d])) || any([y m d] <= 0) || any(abs([y m d]-round([y m d]))>1e-9);
        row      = T{1, dataCols(1:24)};
        allZero  = all(row == 0 | isnan(row));
        outRange = max(abs(row), [], 'all', 'omitnan') > 1;
        if ~(badDate || allZero || outRange), break; end
        T(1,:) = [];
        fprintf('  [trim] Dropped leading junk row in: %s\n', fp);
    end
end

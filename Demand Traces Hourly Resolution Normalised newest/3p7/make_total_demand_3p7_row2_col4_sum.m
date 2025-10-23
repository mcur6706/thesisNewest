%% make_total_demand_3p7_row2_col4_sum.m
% 1) Clean each {STATE}_RefYear_2023_STEP_CHANGE_POE10_withoutEV.csv:
%       - delete the second CSV row
%       - reset header to: Year,Month,Day,1..N
% 2) Sum EV + withoutEV STRICTLY on rows 2..end, cols 4..end.
% 3) CLEAN THE FINAL OUTPUT before saving:
%       - delete its second row
%       - header = Year,Month,Day,1..N
% Output saved in ./demand/ as:
%   {STATE}_3p6_near_optimal_flattening_TOTAL_demand_MW_final_{AVAIL}_TILED_LP.csv

clc; clear; close all;

root   = pwd;
outDir = fullfile(root, 'demand');
if ~exist(outDir, 'dir'), mkdir(outDir); end

%% --------------------------
%% STEP 1: CLEAN withoutEVs
%% --------------------------
baseFiles = dir(fullfile(root, '*_RefYear_2023_STEP_CHANGE_POE10_withoutEV.csv'));
for i = 1:numel(baseFiles)
    fpath = fullfile(baseFiles(i).folder, baseFiles(i).name);
    T = readtable(fpath, 'VariableNamingRule','preserve');
    if height(T) < 1, warning('No data: %s', baseFiles(i).name); continue; end

    % Delete the second CSV row -> first data row in table
    T(1,:) = [];

    % Reset header
    nCols   = width(T);
    newHdr  = ["Year","Month","Day"];
    if nCols > 3, newHdr = [newHdr, string(1:(nCols-3))]; end
    T.Properties.VariableNames = cellstr(newHdr);

    writetable(T, fpath);
    fprintf('[cleaned base] %s\n', baseFiles(i).name);
end

%% -----------------------------------------
%% STEP 2: STRICT row2/col4 ELEMENTWISE SUM
%% -----------------------------------------
evFiles = dir(fullfile(root, '*_3p6_near_optimal_flattening_controlled_demand_MW_final_*_TILED_LP.csv'));
if isempty(evFiles), warning('No EV files found in: %s', root); end

for k = 1:numel(evFiles)
    evPath = fullfile(evFiles(k).folder, evFiles(k).name);
    [~, evName] = fileparts(evFiles(k).name);

    tok = regexp(evName, ...
        '^(?<state>.+?)_3p6_near_optimal_flattening_controlled_demand_MW_final_(?<avail>\d+)_TILED_LP$', ...
        'names');
    if isempty(tok), warning('Skip unexpected EV filename: %s', evFiles(k).name); continue; end
    STATE = tok.state;

    baseName = sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_withoutEV.csv', STATE);
    basePath = fullfile(root, baseName);
    if ~exist(basePath, 'file')
        warning('Missing cleaned withoutEV: %s', baseName);
        continue;
    end

    TEV   = readtable(evPath,   'VariableNamingRule','preserve');
    TBASE = readtable(basePath, 'VariableNamingRule','preserve');

    % Strict sum window indices
    r0 = 2; % start row for summing
    c0 = 4; % start col for summing (skip Year/Month/Day)

    nRows = min(max(0, height(TEV)-(r0-1)),  max(0, height(TBASE)-(r0-1)));
    nCols = min(max(0, width(TEV) -(c0-1)),  max(0, width(TBASE) -(c0-1)));
    if nRows <= 0 || nCols <= 0
        warning('%s: No overlap for row2/col4 sum.', STATE); continue;
    end
    rIdx = r0:(r0+nRows-1);
    cIdx = c0:(c0+nCols-1);

    % Element-wise sum
    A = cell2doubleSafe(TEV{rIdx, cIdx});
    B = cell2doubleSafe(TBASE{rIdx, cIdx});
    S = A + B;
    TEV{rIdx, cIdx} = S;

    %% -------------------------------
    %% STEP 3: CLEAN FINAL OUTPUT CSV
    %% -------------------------------
    Tout = TEV;

    % Delete the second row (first data row)
    if height(Tout) >= 1
        Tout(1,:) = [];
    end

    % Reset header to Year,Month,Day,1..N
    nColsOut = width(Tout);
    newHdr   = ["Year","Month","Day"];
    if nColsOut > 3, newHdr = [newHdr, string(1:(nColsOut-3))]; end
    Tout.Properties.VariableNames = cellstr(newHdr);

    % Save
    outName = strrep(evFiles(k).name, 'controlled_demand_MW_final', 'TOTAL_demand_MW_final');
    outPath = fullfile(outDir, outName);
    writetable(Tout, outPath);
    fprintf('[ok] %s + %s -> demand/%s (cleaned)\n', evFiles(k).name, baseName, outName);
end

fprintf('\nDone. Totals (cleaned) saved in: %s\n', outDir);

%% ------------- helpers -------------
function X = cell2doubleSafe(C)
% Returns double matrix; non-numeric -> NaN.
    if isnumeric(C), X = double(C); return; end
    X = str2double(string(C));
end

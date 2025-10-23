% replaceHeader.m
% Replace legacy CSV header lines in-place across files in the current folder.
% - Looks for:  YEAR,MONTH,DAY,Var4,...,Var27
% - Replaces with: Year,Month,Day,1,2,...,24

% --- SETTINGS ---
RECURSIVE     = false;   % set true to include subfolders
FORCE_REPLACE = false;   % set true to overwrite header unconditionally

% --- Target headers (exact strings) ---
% Keep these as string scalars for easy construction, we will cast to char only for fopen
oldHeader = "YEAR,MONTH,DAY," + strjoin("Var" + string(4:27), ",");
newHeader = "Year,Month,Day," + strjoin(string(1:24), ",");

% --- Gather files ---
if RECURSIVE
    files = dir(fullfile(pwd, '**', '*.csv'));
else
    files = dir('*.csv');
end
fprintf("Found %d CSV files in %s (recursive=%d)\n", numel(files), pwd, RECURSIVE);

% --- Counters for summary ---
nUpdated = 0; nUnchanged = 0; nSkipped = 0; nErrors = 0;

for k = 1:numel(files)
    inPath = fullfile(files(k).folder, files(k).name);   % char
    tmpPath = [inPath '.tmp'];                           % char concat
    bakPath = [inPath '.bak'];                           % char concat

    % Open for reading (text mode)
    fidIn = fopen(inPath, 'rt');
    if fidIn == -1
        warning("Could not open %s for reading. Skipping.", inPath);
        nSkipped = nSkipped + 1;
        continue
    end

    % Read first line (header)
    firstLine = fgetl(fidIn);
    if ~ischar(firstLine)
        warning("File %s appears empty. Skipping.", inPath);
        fclose(fidIn);
        nSkipped = nSkipped + 1;
        continue
    end

    % Normalize header line: strip UTF-8 BOM and stray CR
    firstLine = strrep(firstLine, char(65279), '');   % remove BOM if present
    firstLine = strrep(firstLine, sprintf('\r'), ''); % remove stray CR

    % Decide whether to replace (cast oldHeader to char for strcmp with char line)
    doReplace = FORCE_REPLACE || strcmp(firstLine, char(oldHeader));

    % Open temp file for writing (ensure char path for fopen)
    fidOut = fopen(tmpPath, 'wt');
    if fidOut == -1
        warning("Could not open temp file for %s. Skipping.", inPath);
        fclose(fidIn);
        nSkipped = nSkipped + 1;
        continue
    end

    % Write header (new or original)
    if doReplace
        fprintf(fidOut, "%s\n", char(newHeader));  % cast to char for fprintf
    else
        fprintf(fidOut, "%s\n", firstLine);
    end

    % Copy the remainder verbatim
    while true
        tline = fgetl(fidIn);
        if ~ischar(tline); break; end
        fprintf(fidOut, "%s\n", tline);
    end
    fclose(fidIn);
    fclose(fidOut);

    % Backup original once, then atomically replace
    try
        if ~exist(bakPath, 'file')
            copyfile(inPath, bakPath);
        end
        movefile(tmpPath, inPath, 'f');

        if doReplace
            fprintf("Updated header: %s\n", files(k).name);
            nUpdated = nUpdated + 1;
        else
            fprintf("Header unchanged (no match): %s\n", files(k).name);
            nUnchanged = nUnchanged + 1;
        end
    catch ME
        warning("Failed to finalize %s: %s", inPath, ME.message);
        if exist(tmpPath, 'file'); delete(tmpPath); end
        nErrors = nErrors + 1;
    end
end

% --- Summary ---
fprintf("\nSummary:\n");
fprintf("  Updated:   %d\n", nUpdated);
fprintf("  Unchanged: %d\n", nUnchanged);
fprintf("  Skipped:   %d\n", nSkipped);
fprintf("  Errors:    %d\n", nErrors);
fprintf("Done.\n");

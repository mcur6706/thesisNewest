function replace_csv_headers_in_folder()
% replace_csv_headers_in_folder
% For every CSV in the current folder:
%   If first row == "YEAR,MONTH,DAY,Var4,...,Var27"
%   then replace it with "Year,Month,Day,1,...,24", overwriting the file.

    oldHeader = ['YEAR,MONTH,DAY,', ...
        'Var4,Var5,Var6,Var7,Var8,Var9,Var10,Var11,Var12,Var13,', ...
        'Var14,Var15,Var16,Var17,Var18,Var19,Var20,Var21,Var22,', ...
        'Var23,Var24,Var25,Var26,Var27'];
    
    newHeader = ['Year,Month,Day,', ...
        '1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24'];

    files = dir('*.csv');
    if isempty(files)
        fprintf('No CSV files found in: %s\n', pwd);
        return;
    end

    updatedCount = 0; skippedCount = 0; errorCount = 0;

    for k = 1:numel(files)
        srcPath = fullfile(files(k).folder, files(k).name);

        fidIn = fopen(srcPath, 'rt');  % text mode read
        if fidIn < 0
            fprintf(2, 'ERROR: Cannot open "%s" for reading.\n', srcPath);
            errorCount = errorCount + 1;
            continue;
        end

        % Read first line and normalize BOM / CR
        firstLine = fgetl(fidIn);
        if ischar(firstLine)
            % Strip UTF-8 BOM if present and trailing CR
            firstLine = regexprep(firstLine, '^\xFEFF', '');   % BOM
            firstLine = regexprep(firstLine, '\r$', '');       % CR from CRLF
        else
            firstLine = '';
        end

        if strcmp(firstLine, oldHeader)
            % Prepare temp output file in same folder
            tmpPath = [srcPath, '.tmp'];
            fidOut = fopen(tmpPath, 'wt');  % text mode write
            if fidOut < 0
                fprintf(2, 'ERROR: Cannot open "%s" for writing.\n', tmpPath);
                fclose(fidIn);
                errorCount = errorCount + 1;
                continue;
            end

            % Write the new header
            fprintf(fidOut, '%s\n', newHeader);

            % Copy the rest of the lines verbatim
            while true
                tline = fgetl(fidIn);
                if ~ischar(tline), break; end
                fprintf(fidOut, '%s\n', tline);
            end

            fclose(fidOut);
            fclose(fidIn);

            % Overwrite original atomically
            movefile(tmpPath, srcPath, 'f');  % 'f' = force overwrite
            fprintf('Updated header: %s\n', files(k).name);
            updatedCount = updatedCount + 1;
        else
            fclose(fidIn);
            fprintf('Skipped (header mismatch): %s\n', files(k).name);
            skippedCount = skippedCount + 1;
        end
    end

    fprintf('\nDone. Updated: %d, Skipped: %d, Errors: %d\n', ...
        updatedCount, skippedCount, errorCount);
end

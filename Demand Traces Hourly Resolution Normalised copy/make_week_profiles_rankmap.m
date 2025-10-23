% batch_reshape_ev_profiles.m
% Run from the folder that contains your *_EV_normalised.csv files

inputDir = pwd;                                   % your “Demand Traces …” folder
outRoot  = fullfile(inputDir, 'results');         % keep results here
if ~exist(outRoot, 'dir'), mkdir(outRoot); end

% Match the filenames you showed (tweak if needed)
pattern = '*_RefYear_2023_STEP_CHANGE_POE10_EV_normalised.csv';
files = dir(fullfile(inputDir, pattern));

for k = 1:numel(files)
    inFile = fullfile(files(k).folder, files(k).name);

    % Extract state code from filename (NSW/QLD/SA/TAS/VIC at the start)
    tok = regexp(files(k).name, '^(NSW|QLD|SA|TAS|VIC)', 'tokens', 'once');
    state = iff(~isempty(tok), tok{1}, 'UNKNOWN');

    % Put each state’s outputs in its own subfolder to avoid overwrites
    outDir = fullfile(outRoot, state);
    if ~exist(outDir, 'dir'), mkdir(outDir); end

    % Generate the classic solar-soak + evening V2G discharge profile only
    % (use [] instead to generate ALL built-in scenarios)
    reshape_ev_profiles(inFile, outDir, "solar_soak_evening_v2g");

    fprintf('[done] %s -> %s\n', files(k).name, outDir);
end

function y = iff(cond, a, b), if cond, y=a; else, y=b; end, end

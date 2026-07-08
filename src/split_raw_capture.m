function manifest = split_raw_capture(input_file, out_dir, varargin)
% SPLIT_RAW_CAPTURE  Split a large binary SDR/ADC capture into smaller files.
%
% The chunks overlap so that WiFi frames crossing a file boundary are still
% available completely in at least one chunk.
%
% Example:
%   manifest = split_raw_capture('data/WIFI_CH1_02.dat', 'data/chunks', ...
%       'fs', 1e9, ...
%       'samples_per_chunk', 50e6, ...
%       'overlap_samples', 2e6, ...
%       'sample_type', 'int16', ...
%       'overwrite', true);
%
% Output:
%   manifest              struct array with chunk metadata
%   chunk_manifest.csv    table for lab documentation / Moodle
%   chunk_manifest.mat    MATLAB copy of the manifest

p = inputParser;
addRequired(p, 'input_file', @(x) ischar(x) || isstring(x));
addRequired(p, 'out_dir', @(x) ischar(x) || isstring(x));
addParameter(p, 'fs', 1e9, @(x) isnumeric(x) && isscalar(x) && x > 0);
addParameter(p, 'samples_per_chunk', 50e6, @(x) isnumeric(x) && isscalar(x) && x > 0);
addParameter(p, 'overlap_samples', 2e6, @(x) isnumeric(x) && isscalar(x) && x >= 0);
addParameter(p, 'sample_type', 'int16', @(x) ischar(x) || isstring(x));
addParameter(p, 'byte_order', 'l', @(x) ischar(x) || isstring(x));
addParameter(p, 'overwrite', false, @(x) islogical(x) && isscalar(x));
parse(p, input_file, out_dir, varargin{:});

cfg = p.Results;
input_file = char(input_file);
out_dir = char(out_dir);
sample_type = char(cfg.sample_type);

if ~isfile(input_file)
    error('split_raw_capture:fileNotFound', 'Input file not found: %s', input_file);
end

samples_per_chunk = round(cfg.samples_per_chunk);
overlap_samples = round(cfg.overlap_samples);
if overlap_samples >= samples_per_chunk
    error('split_raw_capture:invalidOverlap', ...
        'overlap_samples must be smaller than samples_per_chunk.');
end

bytes_per_sample = sample_type_bytes(sample_type);
file_info = dir(input_file);
total_samples = floor(file_info.bytes / bytes_per_sample);
if total_samples == 0
    error('split_raw_capture:emptyFile', 'Input file has no complete samples.');
end

if ~isfolder(out_dir)
    mkdir(out_dir);
end

machinefmt = byte_order_to_machinefmt(cfg.byte_order);
[~, base_name, ext] = fileparts(input_file);
if isempty(ext)
    ext = '.dat';
end

fid_in = fopen(input_file, 'r', machinefmt);
if fid_in == -1
    error('split_raw_capture:openInput', 'Cannot open input file: %s', input_file);
end
cleanup_in = onCleanup(@() fclose(fid_in));

step_samples = samples_per_chunk - overlap_samples;
starts = 1:step_samples:total_samples;
n_chunks = numel(starts);

manifest = repmat(struct( ...
    'chunk', 0, ...
    'file', '', ...
    'start_sample', 0, ...
    'end_sample', 0, ...
    'samples', 0, ...
    'start_time_s', 0, ...
    'end_time_s', 0, ...
    'overlap_samples', overlap_samples), n_chunks, 1);

fprintf('Splitting %s\n', input_file);
fprintf('  Total samples      : %d\n', total_samples);
fprintf('  Samples per chunk  : %d\n', samples_per_chunk);
fprintf('  Overlap samples    : %d\n', overlap_samples);
fprintf('  Number of chunks   : %d\n', n_chunks);

for k = 1:n_chunks
    first_sample = starts(k);
    last_sample = min(total_samples, first_sample + samples_per_chunk - 1);
    n_read = last_sample - first_sample + 1;

    out_file = fullfile(out_dir, sprintf('%s_chunk_%04d%s', base_name, k, ext));
    if isfile(out_file) && ~cfg.overwrite
        error('split_raw_capture:outputExists', ...
            'Output exists: %s. Use ''overwrite'', true to replace it.', out_file);
    end

    status = fseek(fid_in, (first_sample - 1) * bytes_per_sample, 'bof');
    if status ~= 0
        error('split_raw_capture:seekFailed', 'Could not seek to sample %d.', first_sample);
    end

    data = fread(fid_in, n_read, [sample_type '=>' sample_type]);
    if numel(data) ~= n_read
        warning('split_raw_capture:shortRead', ...
            'Chunk %d: requested %d samples, read %d.', k, n_read, numel(data));
    end

    fid_out = fopen(out_file, 'w', machinefmt);
    if fid_out == -1
        error('split_raw_capture:openOutput', 'Cannot open output file: %s', out_file);
    end
    cleanup_out = onCleanup(@() fclose(fid_out));
    fwrite(fid_out, data, sample_type);
    delete(cleanup_out);

    manifest(k).chunk = k;
    manifest(k).file = out_file;
    manifest(k).start_sample = first_sample;
    manifest(k).end_sample = first_sample + numel(data) - 1;
    manifest(k).samples = numel(data);
    manifest(k).start_time_s = (first_sample - 1) / cfg.fs;
    manifest(k).end_time_s = (manifest(k).end_sample - 1) / cfg.fs;

    fprintf('  Chunk %4d/%4d: samples %d ... %d -> %s\n', ...
        k, n_chunks, manifest(k).start_sample, manifest(k).end_sample, out_file);
end

manifest_mat = fullfile(out_dir, 'chunk_manifest.mat');
save(manifest_mat, 'manifest');

manifest_csv = fullfile(out_dir, 'chunk_manifest.csv');
try
    writetable(struct2table(manifest), manifest_csv);
catch
    warning('split_raw_capture:csvWriteFailed', ...
        'Could not write CSV manifest. MAT manifest was written.');
end

fprintf('Done. Manifest written to %s\n', manifest_mat);

end


function n = sample_type_bytes(sample_type)
switch lower(sample_type)
    case {'int8', 'uint8', 'char'}
        n = 1;
    case {'int16', 'uint16'}
        n = 2;
    case {'int32', 'uint32', 'single', 'float32'}
        n = 4;
    case {'int64', 'uint64', 'double', 'float64'}
        n = 8;
    otherwise
        error('split_raw_capture:unsupportedType', ...
            'Unsupported sample_type: %s', sample_type);
end
end


function machinefmt = byte_order_to_machinefmt(byte_order)
switch lower(char(byte_order))
    case {'l', 'le', 'little', 'ieee-le'}
        machinefmt = 'ieee-le';
    case {'b', 'be', 'big', 'ieee-be'}
        machinefmt = 'ieee-be';
    otherwise
        machinefmt = 'n';
end
end

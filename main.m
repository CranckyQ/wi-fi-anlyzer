% =========================================================================
% wifianalyzer — Main Entry Point
%
%   main              % uses config.m (default capture WIFI_CH1_02)
%   run_capture('03') % same pipeline, pick capture 01/02/03
%   quick_check('02') % fast burst + 47 MHz preview (Wifi_04-style)
%
% First time: run setup_captures.m (optional — also finds files in Downloads)
% =========================================================================

clear; close all; clc;

repo_root = fileparts(mfilename('fullpath'));
addpath(fullfile(repo_root, 'src'));

cfg = apply_capture_cfg(config());
run_analysis(cfg);

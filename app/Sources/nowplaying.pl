# Runs nowplaying.m. Usage: perl nowplaying.pl PATH_OF_THE_LIBRARY
use strict; use DynaLoader;
my $lib = DynaLoader::dl_load_file($ARGV[0], 0) or die DynaLoader::dl_error();
my $run = DynaLoader::dl_find_symbol($lib, "hud_nowplaying") or die DynaLoader::dl_error();
DynaLoader::dl_install_xsub("main::run", $run); run();

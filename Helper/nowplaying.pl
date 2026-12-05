# Lädt NowPlaying.dylib in perl (Apple-Programm) und startet den Datenstrom.
use strict;
use warnings;
use DynaLoader;
my $lib = DynaLoader::dl_load_file($ARGV[0], 0) or die "Laden fehlgeschlagen: " . DynaLoader::dl_error();
my $sym = DynaLoader::dl_find_symbol($lib, "notch_stream") or die "Symbol fehlt";
my $xs = DynaLoader::dl_install_xsub("main::notch_stream", $sym);
&$xs();

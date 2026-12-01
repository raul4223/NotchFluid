# Carrega a dylib da ponte e chama a função pedida (nf_stream ou nf_send).
# Uso: /usr/bin/perl run.pl /caminho/libnf_media.dylib nf_stream
use DynaLoader;
my ($lib, $fn) = @ARGV;
my $h = DynaLoader::dl_load_file($lib, 0) or die DynaLoader::dl_error();
my $s = DynaLoader::dl_find_symbol($h, $fn) or die "symbol $fn";
DynaLoader::dl_install_xsub("main::go", $s);
go();

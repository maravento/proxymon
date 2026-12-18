#!/usr/bin/perl
# Squidmon - squidmon standalone
# FILE: squidmon/squidmon-standalone.pl
# Pure Perl implementation without Webmin dependencies
# Replaces web-lib.pl and ui-lib.pl

use strict;
use warnings;
use File::Basename ();
require (File::Basename::dirname(__FILE__).'/../ProxymonEnv.pm');
my $proxymon_settings=ProxymonEnv::read_env();

our %config;
our %text;
our %in;
our $module_name = 'squidmon';

# ============================================================
# Configuration and Initialization
# ============================================================

sub init_config {
    # Initialize global configuration
    %config = ();
    return 1;
}

# ============================================================
# Parse GET/POST Parameters
# ============================================================

sub ReadParse {
    my $query_string = '';

    if (($ENV{'REQUEST_METHOD'} // '') eq 'POST') {
        my $cl = $ENV{'CONTENT_LENGTH'} || 0;
        if ($cl > 1_048_576) {
            print "Status: 413 Payload Too Large\n\n";
            exit;
        }
        read(STDIN, $query_string, $cl) if $cl;
    } else {
        $query_string = $ENV{'QUERY_STRING'} || '';
    }

    %in = ();
    foreach my $pair (split(/&/, $query_string)) {
        my ($name, $value) = split(/=/, $pair, 2);
        next unless $name;
        $value //= '';

        # URL decode
        $name =~ tr/+/ /;
        $name =~ s/%([0-9A-Fa-f]{2})/chr(hex($1))/ge;
        $value =~ tr/+/ /;
        $value =~ s/%([0-9A-Fa-f]{2})/chr(hex($1))/ge;

        if (exists $in{$name}) {
            # Handle multiple values
            if (ref($in{$name}) eq 'ARRAY') {
                push @{$in{$name}}, $value;
            } else {
                $in{$name} = [$in{$name}, $value];
            }
        } else {
            $in{$name} = $value;
        }
    }

    return 1;
}

# ============================================================
# Read Configuration Files
# ============================================================

sub read_file {
    my ($file, $config_ref) = @_;
    return 0 unless -f $file;

    %$config_ref = ();
    open(my $fh, '<', $file) or return 0;

    while (<$fh>) {
        chomp;
        next if /^#/ || /^\s*$/;

        if (/^([^=]+)=(.*)$/) {
            my ($key, $value) = ($1, $2);
            $key =~ s/^\s+|\s+$//g;
            $value =~ s/^\s+|\s+$//g;
            $config_ref->{$key} = $value;
        }
    }
    close($fh);
    return 1;
}

# ============================================================
# Module Configuration
# ============================================================

# Single source for the module settings. Every CGI loads them through
# load_config(), so the file path and the factory values are declared
# here and nowhere else.
our $config_file = ProxymonEnv::required($proxymon_settings,'SQUIDMON_CONFIG');

our %config_defaults = (
    'squid_log'        => ProxymonEnv::required($proxymon_settings,'SQUID_LOG_FILE'),
    'max_lines'        => 50000,
    'time_range'       => 24,
    'auto_refresh'     => 0,
    'refresh_interval' => 60,
    'acl_list'         =>
        ProxymonEnv::required($proxymon_settings,'ACL_SQUID_PATH')."/blocktlds.txt=Blocked TLD\n" .
        ProxymonEnv::required($proxymon_settings,'ACL_SQUID_PATH')."/blockdomains.txt=Blocked Sites\n" .
        "regex:^[0-9]{1,3}\\.[0-9]{1,3}\\.[0-9]{1,3}\\.[0-9]{1,3}(:\\d+)?(?=[/?#]|\$)=Block IPv4\n" .
        "regex:(adlinkfly|announce\\.php\\?passkey=|info_hash|iptv|jndi:|mtc[0-9]|\\.onion|peer_id=|porn|psiphon|torrent|ultrasurf)=Blocked Patterns",
);

# Read the live configuration and fill in whatever it does not define.
# The file keeps the ACL list on one line, with \n written literally, so
# it is expanded back into real newlines here.
sub load_config {
    %config = ();
    read_file($config_file, \%config);
    foreach my $key (keys %config_defaults) {
        next if $key eq 'acl_list' && exists $config{$key};
        next if defined $config{$key} && $config{$key} ne '';
        $config{$key} = $config_defaults{$key};
    }
    $config{'squid_log'}=ProxymonEnv::required($proxymon_settings,'SQUID_LOG_FILE');
    $config{'acl_list'} =~ s/\\n/\n/g;
    return 1;
}

# Quote a value for use inside a single-quoted JavaScript string.
sub js_quote {
    my ($str) = @_;
    return '' unless defined $str;
    $str =~ s/\\/\\\\/g;
    $str =~ s/'/\\'/g;
    $str =~ s/\r?\n/\\n/g;
    $str =~ s{</}{<\\/}g;
    return $str;
}

# ============================================================
# Language Support
# ============================================================

sub load_language {
    my ($module) = @_;
    $module ||= $module_name;

    %text = ();

    # Determine language from environment or default to 'en'
    my $lang = $ENV{'LANG'} || 'en';
    $lang =~ s/[._].*$//;  # Drop territory and encoding, e.g. es_CO.UTF-8 -> es
    $lang = 'en' unless ($lang =~ /^[a-z]{2}$/);

    # English is loaded first and always: it is the only complete catalogue.
    # The requested language is then laid over it, so a missing file or a
    # partial translation leaves readable English text instead of blanks.
    my @catalogues = ('en');
    push @catalogues, $lang unless ($lang eq 'en');

    for my $catalogue (@catalogues) {
        my $lang_file = "./lang/$catalogue";
        next unless (-f $lang_file);
        open(my $fh, '<', $lang_file) or next;
        while (<$fh>) {
            chomp;
            next if /^#/ || /^\s*$/;
            if (/^([^=]+)=(.*)$/) {
                my ($key, $value) = ($1, $2);
                $key =~ s/^\s+|\s+$//g;
                $value =~ s/^\s+|\s+$//g;
                $text{$key} = $value;
            }
        }
        close($fh);
    }

    return 1;
}

# ============================================================
# HTML Output Functions
# ============================================================

sub ui_print_header {
    my ($title1, $title2, $title3, $help, $nomodule, $nowebmin) = @_;

    my $title = $title2 || $title1 || 'Squidmon';

    print "Content-Type: text/html; charset=utf-8\n";
    print "Cache-Control: no-cache, no-store, must-revalidate\n";
    print "Pragma: no-cache\n";
    print "\n";

    print <<'EOF';
<!DOCTYPE html>
<html>
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Proxy Monitor</title>
    <style>
        * { margin: 0; padding: 0; box-sizing: border-box; }
        body {
            background: #f5f7fa;
            font-family: 'Segoe UI', Tahoma, Geneva, Verdana, sans-serif;
            padding: 0;
            margin: 0;
        }
        .container { max-width: 1400px; margin: 0 auto; padding: 20px; }
        h1 { color: #333; margin-bottom: 20px; }
    </style>
</head>
<body>
    <div class="container">
EOF

    print "<h1>$title</h1>\n";

    return 1;
}

sub ui_print_footer {
    my ($home_url, $home_title) = @_;

    $home_url ||= '/';
    $home_title ||= 'Home';

    print <<'EOF';
    </div>
</body>
</html>
EOF

    return 1;
}

# ============================================================
# Utility Functions
# ============================================================

sub escape_html {
    my ($text) = @_;
    return '' unless defined $text;
    $text =~ s/&/&amp;/g;
    $text =~ s/</&lt;/g;
    $text =~ s/>/&gt;/g;
    $text =~ s/"/&quot;/g;
    $text =~ s/'/&#39;/g;
    return $text;
}

sub format_number {
    my ($num) = @_;
    return 0 unless defined $num;
    $num =~ s/(\d)(?=(\d{3})+(?!\d))/$1,/g;
    return $num;
}

# Last $count lines of $path, oldest first; empty when it cannot be read.
# Used to complete a short current log with the last rotation.
# Reads the last $count lines of a log in 8 KB blocks from the end. Empty
# lines at the end are dropped, so they never take the place of a record.
sub read_current_log {
    my ($path, $count) = @_;
    my @log_lines = ();
    return () if !$count || $count <= 0;
    open(my $fh, '<', $path) or return ();
    seek($fh, 0, 2);
    my $file_size = tell($fh);
    my $chunk_size = 8192;
    my $buffer = '';
    my $lines_found = 0;

    while ($file_size > 0 && $lines_found < $count) {
        my $read_size = $chunk_size;
        $read_size = $file_size if $file_size < $chunk_size;
        $file_size -= $read_size;

        seek($fh, $file_size, 0);
        read($fh, my $chunk, $read_size);
        $buffer = $chunk . $buffer;

        my @lines = split(/\n/, $buffer);
        $buffer = shift(@lines) if $file_size > 0;

        unshift(@log_lines, @lines);
        $lines_found = scalar(@log_lines);
    }
    close($fh);

    # Keep only last N lines
    @log_lines = splice(@log_lines, -$count) if scalar(@log_lines) > $count;
    return @log_lines;
}

sub read_last_lines {
    my ($path, $count) = @_;
    return () if !$count || $count <= 0 || !-r $path;
    open(my $fh, '-|', 'tail', '-n', $count, '--', $path) or return ();
    chomp(my @lines = <$fh>);
    close($fh);
    return @lines;
}

# ============================================================
# Return 1 to indicate successful module load
# ============================================================

1;

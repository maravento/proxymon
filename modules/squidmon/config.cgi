#!/usr/bin/perl
# Squidmon - config
# FILE: squidmon/config.cgi
use strict;
use warnings;
use Cwd qw(abs_path);
use File::Basename ();
use File::Temp qw(tempfile);
use IO::Handle ();

our ($module_name, %text, %config, %in, $config_file, %config_defaults);

do (File::Basename::dirname(__FILE__).'/squidmon-standalone.pl');
&init_config();
&ReadParse();

$module_name = 'squidmon';
&load_language($module_name);

# Load the live config, with the factory values filling in the rest
&load_config();

my $message = '';
my $message_type = '';

# Handle form submission
if (defined $in{'action'} && $in{'action'} eq 'save') {
    my $origin = $ENV{'HTTP_ORIGIN'} || $ENV{'HTTP_REFERER'} || '';
    my $host   = $ENV{'HTTP_HOST'} || '';
    if ($host eq '' || $origin !~ m{^https?://\Q$host\E(/|$)}) {
        print "Content-Type: text/html; charset=utf-8\n\n";
        print "$text{'cfg_forbidden'}\n";
        exit;
    }

    my $acl_list_value = $in{'acl_list'} || '';
    $acl_list_value =~ s/\r\n/\n/g;

    my $squid_log_value = $config_defaults{'squid_log'};

    # Validate inputs before writing them to disk — squidmon.cgi opens these
    # paths directly, so an unrestricted path here is an arbitrary file read.
    my @validation_errors = ();

    if ($squid_log_value !~ m{^/[a-zA-Z0-9_./-]+$}) {
        push @validation_errors, $text{'cfg_bad_log'};
    }

    foreach my $acl_entry (split(/\n/, $acl_list_value)) {
        my $trimmed = $acl_entry;
        $trimmed =~ s/^\s+|\s+$//g;
        next if $trimmed eq '' || $trimmed =~ /^regex:/;
        if ($trimmed =~ /^([^=]+)=(.+)$/) {
            my $path = $1;
            $path =~ s/^\s+|\s+$//g;
            if ($path !~ m{^/[A-Za-z0-9._/-]+$} ||
                $path =~ m{(?:^|/)\.\.(?:/|$)}) {
                push @validation_errors, "$text{'cfg_bad_acl'}: $path";
            }
        }
    }

    if (@validation_errors) {
        $message = "$text{'cfg_not_saved'}: " . join('; ', @validation_errors);
        $message_type = 'error';
    } else {
    %config = (
        'squid_log' => $squid_log_value,
        'max_lines' => (int($in{'max_lines'}) > 0 && int($in{'max_lines'}) <= 200000)
                       ? int($in{'max_lines'}) : $config_defaults{'max_lines'},
        'time_range' => int($in{'time_range'}) || $config_defaults{'time_range'},
        'acl_list' => $acl_list_value,
        'auto_refresh' => $in{'auto_refresh'} ? 1 : 0,
        'refresh_interval' => int($in{'refresh_interval'}) || $config_defaults{'refresh_interval'}
    );

    my $path = -l $config_file ? abs_path($config_file) : $config_file;
    my $stage;
    my $saved = eval {
        die "Invalid configuration path" unless defined($path) && (!-e $path || -f $path);
        my $mode = -f $path ? ((stat($path))[2] & 0777) : 0600;
        my ($fh, $temp) = tempfile('.squidmon-XXXXXX', DIR => File::Basename::dirname($path));
        $stage = $temp;
        for my $key (sort keys %config) {
            my $value = $config{$key};
            $value =~ s/\r?\n/\\n/g if $key eq 'acl_list';
            print {$fh} "$key=$value\n" or die "Cannot write configuration";
        }
        $fh->flush() && $fh->sync() && close($fh) or die "Cannot finish writing configuration";
        chmod($mode, $stage) && rename($stage, $path) or die "Cannot publish configuration";
        1;
    };
    if ($saved) {
        $message = $text{'cfg_saved'};
        $message_type = 'success';
    } else {
        unlink $stage if defined $stage;
        $message = $text{'cfg_write_failed'};
        $message_type = 'error';
    }
    }
}

# Anti-cache headers
print "Content-Type: text/html; charset=utf-8\n";
print "Cache-Control: no-cache\n";
print "\n";

# Start HTML
print "<!DOCTYPE html>\n<html lang='$text{'lang_code'}'>\n";
print <<'HTML_START';
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <style>
        body {
            background: #f5f7fa;
            font-family: 'Segoe UI', Tahoma, Geneva, Verdana, sans-serif;
            margin: 0;
            padding: 20px;
        }
        .container { max-width: 900px; margin: 0 auto; }
        .header { background: white; padding: 20px; border-radius: 8px; margin-bottom: 20px; box-shadow: 0 2px 8px rgba(0,0,0,0.1); }
        .header h1 { margin: 0; color: #333; }
        .nav { margin-top: 15px; }
        .nav a { display: inline-block; padding: 8px 16px; background: #667eea; color: white; text-decoration: none; border-radius: 4px; margin-right: 10px; }
        .nav a:hover { background: #764ba2; }
        .content-card { background: white; border-radius: 8px; padding: 25px; box-shadow: 0 2px 8px rgba(0,0,0,0.1); margin-bottom: 20px; }
        .form-group { margin-bottom: 20px; }
        .form-group label { display: block; margin-bottom: 8px; font-weight: 600; color: #333; }
        .form-group input, .form-group textarea, .form-group select { width: 100%; padding: 10px; border: 1px solid #ddd; border-radius: 4px; font-size: 13px; box-sizing: border-box; }
        .form-group textarea { min-height: 150px; font-family: monospace; }
        .form-group small { display: block; margin-top: 5px; color: #666; }
        .button-group { display: flex; gap: 10px; }
        .button-group button { padding: 10px 20px; border: none; border-radius: 4px; font-size: 14px; font-weight: 600; cursor: pointer; }
        .button-save { background: #10b981; color: white; }
        .button-save:hover { background: #059669; }
        .button-reset { background: #ef4444; color: white; }
        .button-reset:hover { background: #dc2626; }
        .alert { padding: 15px 20px; border-radius: 8px; margin-bottom: 20px; border-left: 4px solid; }
        .alert-success { background: #d1fae5; color: #065f46; border-left-color: #10b981; }
        .alert-error { background: #fee2e2; color: #991b1b; border-left-color: #dc2626; }
        .checkbox-group { display: flex; align-items: center; }
        .checkbox-group input[type="checkbox"] { margin-right: 10px; width: auto; }
    </style>
HTML_START

# The reset button restores the same factory values the CGI falls back to,
# so they are written here from %config_defaults instead of being repeated.
print "    <title>Squidmon - $text{'config_link'}</title>\n";
print "    <script>\n";
print "    function resetToDefaults() {\n";
print "        if (confirm('" . js_quote($text{'cfg_reset_confirm'}) . "')) {\n";
foreach my $field (qw(squid_log max_lines time_range acl_list refresh_interval)) {
    print "            document.getElementById('$field').value = '" .
          js_quote($config_defaults{$field}) . "';\n";
}
print "            document.getElementById('auto_refresh').checked = " .
      ($config_defaults{'auto_refresh'} ? 'true' : 'false') . ";\n";
print "        }\n";
print "    }\n";
print "    </script>\n";

print <<HTML_HEAD_END;
</head>
<body>
    <div class="container">
        <div class="header">
            <h1>⚙️ Squidmon - $text{config_link}</h1>
            <div class="nav">
                <a href="squidmon.cgi">← $text{cfg_back}</a>
            </div>
        </div>
HTML_HEAD_END

# Show message if exists
if ($message) {
    print "<div class='alert alert-$message_type'>\n";
    print escape_html($message) . "\n";
    print "</div>\n";
}

# Print form
print "<div class='content-card'>\n";
print "<form method='POST'>\n";
print "<input type='hidden' name='action' value='save'>\n";

print "<div class='form-group'>\n";
print "<label for='squid_log'>$text{'cfg_log'}</label>\n";
print "<input type='text' id='squid_log' name='squid_log' readonly value='" . escape_html($config{'squid_log'}) . "'>\n";
print "<small>proxymon.env: " . escape_html($config_defaults{'squid_log'}) . "</small>\n";
print "</div>\n";

print "<div class='form-group'>\n";
print "<label for='max_lines'>$text{'cfg_max'}</label>\n";
print "<input type='number' id='max_lines' name='max_lines' value='" . escape_html($config{'max_lines'}) . "' min='1000' max='200000' step='1000'>\n";
print "<small>$text{'cfg_max_help'}</small>\n";
print "</div>\n";

print "<div class='form-group'>\n";
print "<label for='time_range'>$text{'cfg_range'}</label>\n";
print "<input type='number' id='time_range' name='time_range' value='" . escape_html($config{'time_range'}) . "' min='1' step='1'>\n";
print "<small>$text{'cfg_range_help'}</small>\n";
print "</div>\n";

print "<div class='form-group'>\n";
print "<label for='acl_list'>$text{'cfg_acl'}</label>\n";
print "<textarea id='acl_list' name='acl_list' placeholder='$text{'cfg_acl_example'}'>" . escape_html($config{'acl_list'}) . "</textarea>\n";
print "<small>$text{'cfg_acl_help'}</small>\n";
print "</div>\n";

print "<div class='form-group checkbox-group'>\n";
print "<input type='checkbox' id='auto_refresh' name='auto_refresh'" . ($config{'auto_refresh'} ? ' checked' : '') . ">\n";
print "<label for='auto_refresh' style='margin: 0;'>$text{'cfg_auto'}</label>\n";
print "</div>\n";

print "<div class='form-group'>\n";
print "<label for='refresh_interval'>$text{'cfg_interval'}</label>\n";
print "<input type='number' id='refresh_interval' name='refresh_interval' value='" . escape_html($config{'refresh_interval'}) . "' min='30' step='10'>\n";
print "<small>$text{'cfg_interval_help'}</small>\n";
print "</div>\n";

print "<div class='button-group'>\n";
print "<button type='submit' class='button-save'>💾 $text{'cfg_save'}</button>\n";
print "<button type='button' class='button-reset' onclick='resetToDefaults()'>↻ $text{'cfg_reset'}</button>\n";
print "</div>\n";

print "</form>\n";
print "</div>\n";

print "</div>\n"; # End container
print "</body>\n";
print "</html>\n";

exit;

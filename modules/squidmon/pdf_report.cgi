#!/usr/bin/perl
# Squidmon - pdf report
# FILE: squidmon/pdf_report.cgi
use strict;
use warnings;
use File::Basename ();

print "Content-type: text/html; charset=utf-8\n\n";

# Variables
our (%config, %in, %text, $config_file, %config_defaults);

eval {
    # load config
    if (-e File::Basename::dirname(__FILE__).'/squidmon-standalone.pl') {
        require (File::Basename::dirname(__FILE__).'/squidmon-standalone.pl');
        &init_config() if defined &init_config;
        &ReadParse()   if defined &ReadParse;
    }

    my $module_name = 'squidmon';
    &load_language($module_name) if defined &load_language;

    &load_config() if defined &load_config;

    my $log_file       = $config{'squid_log'};
    my $max_lines      = $in{'max_lines'} || $config{'max_lines'};
    my $time_range     = $in{'time_range'} || $config{'time_range'};
    my $specific_client = $in{'client_ip'} || '';

    # Validate as plain integers — these come straight from request params
    $max_lines  = $config_defaults{'max_lines'} unless $max_lines  =~ /^\d+$/;
    $max_lines  = 200000 if $max_lines > 200000;
    $time_range = $config_defaults{'time_range'} unless $time_range =~ /^\d+$/;
    $specific_client = '' unless $specific_client =~ /^[0-9a-fA-F.:]*$/; # IPv4/IPv6 only

    $max_lines = 100000 if $time_range > 168 && $max_lines < 100000;
    my $time_threshold = time() - ($time_range * 3600);

    my (%stats, %client_traffic, %domain_stats, %hourly_stats);
    %stats = (total_requests => 0, blocked_requests => 0, allowed_requests => 0);

    if (!-f $log_file) {
        print "<p><strong>$text{'error_log_not_found'}:</strong> <code>" . escape_html($log_file) . "</code></p>";
        return;
    }

    # Read the last lines of the log
    my @log_lines = read_current_log($log_file, $max_lines);
    # A short current log, as right after a rotation, is completed with the last rotation
    if ($max_lines > 0 && scalar(@log_lines) < $max_lines) {
        unshift(@log_lines, read_last_lines("$log_file.1", $max_lines - scalar(@log_lines)));
    }

    # Range of the lines read: when the oldest is newer than the threshold,
    # the period is only partly covered and the title says so
    my ($oldest_read, $first_used, $last_used);
    foreach my $line (@log_lines) {
        next unless $line =~ /^(\d+\.\d+)\s+\S+\s+(\S+)\s+(\S+)\s+\S+\s+\S+\s+(?!error:[a-z])(https?:\/\/)?([^\s\/]+)([^\s]*)/;

        my ($timestamp, $client, $action_code, $domain) = ($1, $2, $3, $5);
        $oldest_read = $timestamp if !defined $oldest_read || $timestamp < $oldest_read;
        next if $timestamp < $time_threshold;
        $first_used = $timestamp if !defined $first_used || $timestamp < $first_used;
        $last_used  = $timestamp if !defined $last_used  || $timestamp > $last_used;
        next if $specific_client && $client ne $specific_client;

        $stats{total_requests}++;
        my $is_blocked = ($action_code =~ /^TCP_DENIED/) ? 'Blocked' : 'Allowed';
        $stats{'blocked_requests'}++ if $is_blocked eq 'Blocked';
        $stats{'allowed_requests'}++ if $is_blocked eq 'Allowed';

        $client_traffic{$client}{total}++;
        $client_traffic{$client}{$is_blocked}++;
        $domain_stats{$domain}{total}++;
        $domain_stats{$domain}{$is_blocked}++;
        $domain_stats{$domain}{clients}{$client}++;

        my ($hour) = (localtime($timestamp))[2];
        $hourly_stats{$hour}{total}++;
        $hourly_stats{$hour}{$is_blocked}++;
    }

    # HTML output
    print "<!DOCTYPE html>\n<html lang='$text{'lang_code'}'>\n<head>\n<meta charset=\"UTF-8\">\n";
    print "<title>Proxy Monitor - $text{'pdf_title'}</title>\n";
    print <<'HTMLHEAD';
<style>
body { font-family: Arial, sans-serif; margin:20px; color:#000; font-size:12px; }
.header { text-align:center; border-bottom:2px solid #333; padding-bottom:10px; margin-bottom:20px; }
.summary { background:#f5f5f5; padding:15px; margin-bottom:20px; border-radius:5px; }
table { width:100%; border-collapse:collapse; margin-bottom:20px; }
th { background:#333; color:#fff; padding:8px; text-align:left; border:1px solid #555; }
td { padding:8px; border:1px solid #ddd; vertical-align:top; }
.section-title { background:#4b5563; color:#fff; padding:10px; margin:20px 0 10px 0; border-radius:4px; }
.blocked { color:#dc2626; font-weight:bold; }
.allowed { color:#10b981; font-weight:bold; }
.traffic { color:#3b82f6; font-weight:bold; }
@media print { .no-print { display:none; } body { margin:0; } }
</style>
</head>
<body>
<div class="header">
HTMLHEAD

    my $time_label = ($time_range == 24) ? $text{'range_24h'}
                   : ($time_range == 168) ? $text{'range_7d'}
                   : ($time_range == 720) ? $text{'range_30d'}
                   : "$text{'stat_last'} $time_range $text{'stat_hours'}";
    if (defined $oldest_read && $oldest_read > $time_threshold) {
        # Month names in the report language, whatever the server locale
        my @months = split(/ /, $text{'months_short'});
        my $short_date = sub {
            my @t = localtime($_[0]);
            return sprintf('%02d %s %02d:%02d', $t[3], $months[$t[4]], $t[2], $t[1]);
        };
        $time_label .= " — $text{'pdf_data_from'} " . $short_date->($first_used)
            . " $text{'pdf_data_to'} " . $short_date->($last_used);
    }

    if ($specific_client) {
        print "<h1>Proxy Monitor - $text{'pdf_client_title'}: " . escape_html($specific_client) . "</h1>";
    } else {
        print "<h1>Proxy Monitor - $text{'pdf_title'}</h1>";
    }
    print "<p>$text{'pdf_generated'}: " . do { my @n = localtime; sprintf('%04d-%02d-%02d %02d:%02d:%02d', $n[5]+1900, $n[4]+1, @n[3,2,1,0]) } . "</p>";
    print "<p>$text{'time_period'}: $time_label</p></div>";

    my $total = $stats{total_requests} || 1;
    my $allowed_p = sprintf("%.1f", ($stats{allowed_requests}/$total)*100);
    my $blocked_p = sprintf("%.1f", ($stats{blocked_requests}/$total)*100);

    print "<div class='summary'>";
    print "<h2>📊 $text{'pdf_summary'}</h2>";
    print "<p><strong>$text{'stat_total_requests'}:</strong> <span class='traffic'>" . format_number($stats{total_requests}) . "</span></p>";
    print "<p><strong>$text{'stat_allowed'}:</strong> <span class='allowed'>" . format_number($stats{allowed_requests}) . " ($allowed_p%)</span></p>";
    print "<p><strong>$text{'stat_blocked'}:</strong> <span class='blocked'>" . format_number($stats{blocked_requests}) . " ($blocked_p%)</span></p>";
    print "<p><strong>$text{'pdf_unique'}:</strong> " . format_number(scalar keys %client_traffic) . "</p>";
    print "</div>";

    print "<div class='no-print' style='background:#ffeb3b;padding:10px;border-radius:5px;'>";
    print "💾 $text{'pdf_save_hint'}</div>";

    # Table of main domains
    print "<div class='section-title'>🌐 $text{'pdf_top_domains'}</div><table>";
    print "<tr><th>$text{'domain'}</th><th>$text{'total'}</th><th>$text{'stat_allowed'}</th><th>$text{'stat_blocked'}</th><th>$text{'pdf_clients'}</th></tr>";
    my $count = 0;
    for my $domain (sort { ($domain_stats{$b}{total}||0) <=> ($domain_stats{$a}{total}||0) } keys %domain_stats) {
        last if $count++ >= 15;
        my $t = $domain_stats{$domain}{total} || 0;
        my $a = $domain_stats{$domain}{Allowed} || 0;
        my $b = $domain_stats{$domain}{Blocked} || 0;
        my $c = scalar keys %{$domain_stats{$domain}{clients}||{}};
        print "<tr><td>".escape_html($domain)."</td><td>".format_number($t)."</td><td class='allowed'>".format_number($a)."</td><td class='blocked'>".format_number($b)."</td><td>$c</td></tr>";
    }
    print "</table>";

    # Traffic by hour
    print "<div class='section-title'>🕒 $text{'pdf_by_hour'}</div><table>";
    print "<tr><th>$text{'pdf_hour'}</th><th>$text{'total'}</th><th>$text{'stat_allowed'}</th><th>$text{'stat_blocked'}</th><th>$text{'pdf_rate'}</th></tr>";
    for my $hour (sort { $a <=> $b } keys %hourly_stats) {
        my $t = $hourly_stats{$hour}{total} || 0;
        my $a = $hourly_stats{$hour}{Allowed} || 0;
        my $b = $hourly_stats{$hour}{Blocked} || 0;
        my $rate = $t > 0 ? sprintf("%.1f", ($b/$t)*100) : "0.0";
        print "<tr><td>$hour:00 - $hour:59</td><td>".format_number($t)."</td><td class='allowed'>".format_number($a)."</td><td class='blocked'>".format_number($b)."</td><td>$rate%</td></tr>";
    }
    print "</table>";

    # Top clients
    print "<div class='section-title'>💻 $text{'pdf_top_clients'}</div><table>";
    print "<tr><th>$text{'client_ip'}</th><th>$text{'total'}</th><th>$text{'stat_allowed'}</th><th>$text{'stat_blocked'}</th><th>$text{'pdf_rate'}</th></tr>";
    my $client_count = 0;
    for my $client (sort { ($client_traffic{$b}{total}||0) <=> ($client_traffic{$a}{total}||0) } keys %client_traffic) {
        last if $client_count++ >= 15;
        my $t = $client_traffic{$client}{total} || 0;
        my $a = $client_traffic{$client}{Allowed} || 0;
        my $b = $client_traffic{$client}{Blocked} || 0;
        my $rate = $t > 0 ? sprintf("%.1f", ($b/$t)*100) : "0.0";
        print "<tr><td>".escape_html($client)."</td><td>".format_number($t)."</td><td class='allowed'>".format_number($a)."</td><td class='blocked'>".format_number($b)."</td><td>$rate%</td></tr>";
    }
    print "</table></body></html>";

}; # end eval

if ($@) {
    print "<h3 style='color:red;'>" . ($text{'pdf_error'} // 'Error generating report') . ": $@</h3>";
}


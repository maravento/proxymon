#!/usr/bin/perl
# Squidreports - user detail
# FILE: squidreports/user_detail.cgi
#
# Squidreports is a reimplementation of LightSquid, modified by maravento in 2026.
# Original work: LightSquid Project (c) 2004-2005 Sergey Erokhin aka ESL
#
# This program is free software; you can redistribute it and/or
# modify it under the terms of the GNU General Public License
# as published by the Free Software Foundation; either version 2
# of the License, or (at your option) any later version.
#
# See the GNU General Public License for more details.

print "Content-Type: text/html\n\n";

use File::Basename;
push (@INC,(fileparse($0))[1]);

use CGI;
require "squidreports.cfg";
require "paths.pl";
require "common.pl";
require "WeeklyReport.pm";


$co=new CGI;

$year =$co->param('year');
$month=$co->param('month');
$day  =$co->param('day');
$user =$co->param('user');
$mode =$co->param('mode');

# Validate all CGI parameters before use in filesystem paths.
# Reject anything that could be used for path traversal.
MyDie("invalid year")  unless defined $year  && $year  =~ /^\d{4}$/;
# "all" is the month the yearly links publish, so it is accepted here and
# resolved to an empty mask below. Any other shape is still rejected.
MyDie("invalid month") unless defined $month && $month =~ /^(\d{2}|all)$/;
MyDie("invalid user")  unless defined $user  && $user  =~ /^[A-Za-z0-9._\@-]+$/ && $user !~ /\.\./;
$mode = "day" unless defined $mode && $mode =~ /^(day|month|year|week)$/;
# "all" names the whole year, so it only pairs with the yearly period
$mode = "year" if ($month eq "all" && $mode ne "week");
# Only the daily report is addressed by day. The monthly and yearly links
# are built without one, so requiring it here rejected every one of them.
if ($mode eq "day") {
  MyDie("invalid day") unless defined $day && $day =~ /^\d{2}$/;
} else {
  $day = "";
}

InitTPL("user_detail", scalar $co->param('tpl'));

ReplaceTPL(WEEK_CONTROLS, "");
my $weekly;
if (($co->param('mode') // '') eq 'week') {
  $weekly = eval { WeeklyReport::metro_context($co, $reportpath) };
  MyDie("invalid weekly period") unless $weekly;
  ReplaceTPL(WEEK_CONTROLS, $weekly->{controls});
}


if ($weekly) {
  $mode="week";
  $workperiod=$weekly->{title};
} elsif ($mode eq "month") {
  $workperiod="##MSG_WHOLE## ##MSG_MONTH## - $year $MonthName[$month]";
  $mask = "$year$month";
} elsif ($mode eq "year") {
  $workperiod="##MSG_WHOLE## ##MSG_YEAR## - $year";
  $mask = "$year";
} else {
  $workperiod="$day $MonthName[$month] $year";
  $mask = "$year$month$day";
  $mode = "day"
}

@datelist=$weekly ? @{$weekly->{dirs}} : sort glob "$reportpath/$mask*";

$calculatedtotal=0;
foreach $workday (sort @datelist) {
  GetRealName($workday,"?"); 
  GetGroup($workday);
  
  open(my $ffUser, '<', "$workday/$user") or next;   # the user had no activity that day
  $totalsize=<$ffUser>;chomp $totalsize;$totalsize=~s/total: //;
  while (<$ffUser>) {
    ($site,$size,$hit)=split;
    $h{$site}{hit} +=$hit;
    $h{$site}{size}+=$size;
    $calculatedtotal+=$size
  }
  close $ffUser;
}


#---------
# check - exist current user in .bigfiles
# only in DAY mode
if ($mode eq "day") {
  if (open(my $ffBig, '<', "$reportpath/$year$month$day/.bigfiles")) {
    while (<$ffBig>) {
      ($buser,$btime,$bsize,$blink)=split;
      $flagbigfiles=1 if ($buser eq $user);
    }
    close $ffBig;
  }
} 

if ($flagbigfiles) {
    $bigfiles_B="##MSG_BIG_FILES_USER##";
    $bigfiles_L="bigfiles.cgi?year=$year&month=$month&day=$day&user=$user";
}
#---------


$N=0;
$total=0;
foreach $site (sort {$h{$b}{size} <=> $h{$a}{size}} keys %h)  {
  $N++;
  $hit=$h{$site}{hit};
  $size=$h{$site}{size};
  $total+=$size;
  # A day of zero byte requests is valid, and every share of zero is zero
  $percent   =($calculatedtotal > 0)?sprintf("%2.1f",int($size*1000/$calculatedtotal)/10):"0.0";
  $printhit  =FineDec($hit);
  $printsize =FineDec($size);
  $printtotal=FineDec($total);

  $siteurl_L=(($site =~ /:\d+$/) ? "https://" : "http://") . escapeHtml($site);
  $siteurl_B=escapeHtml($site);

  $rowattr = ($N & 1)?$hTPLVARIABLE{oddattr}:$hTPLVARIABLE{evenattr};
  
  $tmp=$hTPL{site};
  $tmp=~s/##NUM##/$N/;
  $tmp=~s/##SITEURL_L##/$siteurl_L/g;
  $tmp=~s/##SITEURL_B##/$siteurl_B/g;
  $tmp=~s/##SITECONNECT##/$printhit/;
  $tmp=~s/##SITEBYTES##/$printsize/;
  $tmp=~s/##SITETOTAL##/$printtotal/;
  $tmp=~s/##SITEPERCENT##/$percent/;
  $tmp=~s/##ROWATTR##/$rowattr/;
  $tpl{site} .= $tmp;
  
}

$printtotalsize=FineDec($calculatedtotal);
	
$printuser="$user";
$printuser .= " (".GetRealName("?",$user).")" if ($userealname != 0);
      
ReplaceTPL(USER,$printuser);
ReplaceTPL(TOTAL,$printtotalsize);
ReplaceTPL(WORKPERIOD,$workperiod);
ReplaceTPL(GROUP,(defined $hGroup{$user})?"$hGroupName{$hGroup{$user}}":"?");
  

ReplaceTPL_URL(TIMEURL,"user_time.cgi?year=$year&month=$month&day=$day&user=$user&mode=$mode","##MSG_TIME_LINK##");
ReplaceTPL_URL(BIGFILESURL,$bigfiles_L,$bigfiles_B);
      
ApplyTPL();
HideTPL("timereport") if (($timereport == 0) || ($mode ne "day"));
HideTPL("group")      if ($showgrouplink == 0);
PrintTPL();


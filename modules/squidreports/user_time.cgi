#!/usr/bin/perl
# Squidreports - user time
# FILE: squidreports/user_time.cgi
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
$mode = "day" unless defined $mode && $mode =~ /^(day|month|year)$/;
# "all" names the whole year, so it only pairs with the yearly period
$mode = "year" if ($month eq "all");
# Only the daily report is addressed by day. The monthly and yearly links
# are built without one, so requiring it here rejected every one of them.
if ($mode eq "day") {
  MyDie("invalid day") unless defined $day && $day =~ /^\d{2}$/;
} else {
  $day = "";
}
InitTPL("user_time", scalar $co->param('tpl'));

if      ($mode eq "month") {
  $workperiod="##MSG_WHOLE## ##MSG_MONTH## - $year $MonthName[$month]";
  $mask = "$year$month";
} elsif ($mode eq "year") {
  $workperiod="##MSG_WHOLE## ##MSG_YEAR## - $year";
  $mask = "$year";
} else {
  $workperiod="$day $MonthName[$month] $year";
  $mask = "$year$month$day";
}

#@datelist=sort glob "$reportpath/$mask*";
@datelist=glob "$reportpath/$mask*";

$calculatedtotal=0;
foreach $workday (sort @datelist) {
  GetRealName($workday,"?");
  open(my $ffUser, '<', "$workday/$user") or next;   # the user had no activity that day
  $totalsize=<$ffUser>;chomp $totalsize;$totalsize=~s/total: //;

  while (<$ffUser>) {
    ($site,$size,$hit,@hlog)=split;
    $h{$site}{hit}  +=$hit;
    $h{$site}{size} +=$size;
    $calculatedtotal+=$size;

    for ($h=0;$h<24;$h++) {
      ($ttime,$tsize)=split /-/,$hlog[$h];
      $hsitetime{$site}[$h]+=$tsize;
      $htime[$h]+=$ttime;
      $hsize[$h]+=$tsize;
    }
  }  
  close $ffUser;
}

$tmp=$hTPL{site};
$tmp=~s/##URL##/##MSG_TOTAL##/;
$tmp=~s/##NUM##//;
$tmp=~s/##ROWATTR##/$hTPLVARIABLE{totalattr}/;

$HH="00";
$total=0;
for ($h=0;$h<24;$h++) {
  $size = sprintf("%.1f",$hsize[$h]/(1024*1024));
  $size = "." if (0 == $hsize[$h]);
  $total+=$hsize[$h];
  $tmp=~s/##T$HH##/$size/;
  $HH++;
}    

$printsize =FineDec($total);
$tmp=~s/##URLSIZE##/$printsize/;
$tpl{site} .= $tmp;

$tmptotal=$tmp;

$N=0;
$Color=0;
$total=0;

foreach $site (sort {$h{$b}{size} <=> $h{$a}{size}} keys %h)  {
  $N++;
  $HH="00";
  $size=$h{$site}{size};
  
  $lastsite=$site;
  next if ($N > $usertimelimit);
  
  $printsize =FineDec($size);
  
  $tmp=$hTPL{site};
  $site_escaped=escapeHtml($site);
  $tmp=~s/##URL##/$site_escaped/;
  for ($h=0;$h<24;$h++) {
    $size = sprintf("%.1f",$hsitetime{$site}[$h]/(1024*1024));
    $size = "." if (0 == $hsitetime{$site}[$h]);
    $tmp=~s/##T$HH##/$size/;
    $HH++;
  }

  $rowattr = (++$Color & 1)?$hTPLVARIABLE{oddattr}:$hTPLVARIABLE{evenattr};

  $tmp=~s/##NUM##/$N/;
  $tmp=~s/##URLSIZE##/$printsize/;
  $tmp=~s/##ROWATTR##/$rowattr/;
  $tpl{site} .= $tmp;

}

if ($N > $usertimelimit) {
  $site=$lastsite;
  $HH="00";
  $tmp=$hTPL{site};
  $tmp=~s/##URL##/\.\.\./;
  $ttt="...";
  for ($h=0;$h<24;$h++) {
    $tmp=~s/##T$HH##/$ttt/;
    $HH++;
  }    

  $rowattr = (++$Color & 1)?$hTPLVARIABLE{oddattr}:$hTPLVARIABLE{evenattr};

  $tmp=~s/##NUM##/\.\.\./;
  $tmp=~s/##URLSIZE##/\.\.\./;
  $tmp=~s/##ROWATTR##/$rowattr/;
  $tpl{site} .= $tmp;

  $printsize =FineDec($size);
  $HH="00";
  $tmp=$hTPL{site};
  $site_escaped=escapeHtml($site);
  $tmp=~s/##URL##/$site_escaped/;
  for ($h=0;$h<24;$h++) {
    $size = sprintf("%.1f",$hsitetime{$site}[$h]/(1024*1024));
    $size = "." if (0 == $hsitetime{$site}[$h]);
    $tmp=~s/##T$HH##/$size/;
    $HH++;
  }    

  $rowattr = (++$Color & 1)?$hTPLVARIABLE{oddattr}:$hTPLVARIABLE{evenattr};

  $tmp=~s/##NUM##/$N/;
  $tmp=~s/##URLSIZE##/$printsize/;
  $tmp=~s/##ROWATTR##/$rowattr/;
  $tpl{site} .= $tmp;
}

$tpl{site} .= $tmptotal;

$printtotalsize=FineDec($calculatedtotal);
	      
$printuser="$user";
$printuser .= " (".GetRealName("?",$user).")" if ($userealname != 0);

ReplaceTPL(USER,$printuser);
ReplaceTPL(WORKPERIOD,$workperiod);
      
ApplyTPL();
PrintTPL();


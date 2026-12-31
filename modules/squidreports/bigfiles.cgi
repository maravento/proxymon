#!/usr/bin/perl
# Squidreports - bigfiles
# FILE: squidreports/bigfiles.cgi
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

$year        =$co->param('year');
$month       =$co->param('month');
$day         =$co->param('day');
$filteruser  =$co->param('user');

# Validate: year=4 digits, month/day=2 digits, user=safe charset with no '..'
MyDie("invalid year/month/day\n") unless ($year =~ /^\d{4}$/ && $month =~ /^\d{2}$/ && $day =~ /^\d{2}$/);
if ($filteruser ne "" && ($filteruser !~ /^[A-Za-z0-9._@-]+$/ || $filteruser =~ /\.\./)) {
    $filteruser = "";
}

InitTPL("bigfiles", scalar $co->param('tpl'));

$n=1;

$total=0;

$workperiod=" $day $MonthName[$month] $year";

open FF,"<$reportpath/$year$month$day/.bigfiles" or MyDie("can't open .bigfiles - $!");

$N=0;
while (<FF>) {
 ($user,$time,$size,$link)=split;
 $link=escapeHtml($link);

 if ($filteruser ne "") {
   next unless ($filteruser eq $user);
 };

 $N++;

 $total+=$size;
 $printsize=FineDec($size);

 $rowattr = ($N & 1)?$hTPLVARIABLE{oddattr}:$hTPLVARIABLE{evenattr};

 $url_L=URLEncode("user_detail.cgi?year=$year&month=$month&day=$day&user=$user");
 $url_B=escapeHtml($user);

 $url_L =~ s/#/%23/;

 $tmp=$hTPL{bigfile};
 $tmp=~s/##BFILENUM##/$N/;
 $tmp=~s/##BFILETIME##/$time/;
 $tmp=~s/##BFILEUSER_L##/$url_L/;
 $tmp=~s/##BFILEUSER_B##/$url_B/;
 $tmp=~s/##BFILESIZE##/$printsize/;
 $tmp=~s/##BFILELINK##/$link/;
 $tmp=~s/##ROWATTR##/$rowattr/; 
 $tpl{bigfile} .= $tmp;
}

close FF;

$printsize=FineDec($total);
$tmp=$hTPL{bigfile};
$tmp=~s/##BFILENUM##/ /;
$tmp=~s/##BFILETIME##/ /;
$tmp=~s/##BFILEUSER_L##//;
$tmp=~s/##BFILEUSER_B##/##MSG_TOTAL##/;
$tmp=~s/##BFILESIZE##/$printsize/;
$tmp=~s/##BFILELINK##/ /;
$tmp=~s/##ROWATTR##/$hTPLVARIABLE{total}/; 
$tpl{bigfiletotal} = $tmp;


ReplaceTPL(DATE,$workperiod);
		
ReplaceTPL(REPORTUSER,$filteruser);
ApplyTPL();
HideTPL("reportuser") if ($filteruser eq "");
PrintTPL();


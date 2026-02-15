#!/usr/bin/perl
#
# Copyright (c) 2017-2018 Biasiotto Riccardo
# 
# This program is free software: you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation; either version 3 of the License, or
# (at your option) any later version.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program.  If not, see <http://www.gnu.org/licenses/>.
# 
# See the File README and COPYING for more detail about License
#
# Program: PGenerator_cmd.pl            
# Version: 1.0                         
#########################################
#                Modules                #
#########################################
use Cwd;
use Config;
use Time::HiRes qw(usleep);
use IO::Socket::INET;
use IO::Select;
use Getopt::Long;
use File::Copy;
use File::Basename;
use threads;
use threads::shared;
use MIME::Base64;
use IPC::Open2;
use File::Path;
use Digest::MD5;
use List::Util qw(sum);

#########################################
#              Shared Dir               #
#########################################
BEGIN { use lib $shared_dir="/usr/share/PGenerator"; }
chdir($shared_dir);

#########################################
#                 My pm                 #
#########################################
do "version.pm"       || die "Error";
do "command.pm"       || die "Error";
do "variables.pm"     || die "Error";
do "conf.pm"          || die "Error";
do "info.pm"          || die "Error";
do "file.pm"          || die "Error";
do "log.pm"           || die "Error";
do "pattern.pm"       || die "Error";
do "daemon.pm"        || die "Error";
do "client.pm"        || die "Error";
do "discovery.pm"     || die "Error";

#########################################
#               Variables               #
#########################################
$i=0;
for(split(" ",$ENV{$pg_cmd_env})) { $ARGV[$i++]=decode_base64($_); }
$action=$ARGV[0];
$0=basename($0)." $action";

#
# main
#
&reboot()                 if($action eq "REBOOT");
&halt()                   if($action eq "HALT");
&set_gpu_memory()         if($action eq "SET_GPU_MEMORY");
&set_dtoverlay()          if($action eq "SET_DTOVERLAY");
&set_boot_config()        if($action eq "SET_BOOT_CONFIG");
&set_refresh()            if($action eq "SET_REFRESH");
&set_cea_dmt()            if($action eq "SET_CEA_DMT");
&set_hostname()           if($action eq "SET_HOSTNAME");
&set_net_to_use()         if($action eq "SET_NET_TO_USE");
&set_output_range()       if($action eq "SET_OUTPUT_RANGE");
&set_scaling_governor()   if($action eq "SET_SCALING_GOVERNOR");
&set_discoverable()       if($action eq "SET_DISCOVERABLE");
&wifi_status()            if($action eq "GET_WIFI_STATUS");
&wifi_scan()              if($action eq "WIFI_SCAN");
&wifi_apply_conf()        if($action eq "WIFI_APPLYCONF");
&wifi_ap_apply_conf()     if($action eq "WIFI_AP_APPLYCONF");
&open_iptables_for_ls()   if($action eq "OPEN_IPTABLES_FOR_LS");
&set_pgenerator_conf()    if($action eq "SET_PGENERATOR_CONF");
&set_plugin()             if($action eq "SET_PLUGIN");
&bash_cmd()               if($action eq "BASH_CMD");


#
# functions 
#

###############################################
#             Wifi Scan function              #
###############################################
sub wifi_status (@) {
 my $response = "";
 $interface=$ARGV[1];
 # validation
 $interface=~s/ //g;
 return if($interface eq "");
 chomp($response=`$wpa_cli -i $interface status`);
 print $response;
}

###############################################
#             Wifi Scan function              #
###############################################
sub wifi_scan (@) {
 my $response = "";
 $interface=$ARGV[1];
 # validation
 $interface=~s/ //g;
 return if($interface eq "");
 system("$wpa_cli -i $interface scan &>/dev/null");
 sleep(1);
 $response=`$wpa_cli -i $interface scan_results`;
 print $response;
}

###############################################
#          Wifi AP Password function          #
###############################################
sub wifi_ap_apply_conf (@) {
 my $response = "";
 $ssid=$ARGV[1];
 $password=$ARGV[2];
 my $content=&read_from_file($hostapd_conf);
 $content=~s/ssid=.*/ssid=$ssid/;
 $content=~s/wpa_passphrase=.*/wpa_passphrase=$password/;
 &write_file("$hostapd_conf.tmp",$hostapd_conf,$content);
 system("$hostapd_init restart");
}

###############################################
#            Apply Conf function              #
###############################################
sub wifi_apply_conf (@) {
 my ($response,$psk_pass) = "";
 $interface=$ARGV[1];
 $ssid=$ARGV[2];
 $password=$ARGV[3];
 return if($interface eq "");
 $pid = open2($CMD_READ, $CMD_WRITE, "$wpa_passphrase '$ssid'");
 print $CMD_WRITE "$password\n";
 close(CMD_WRITE);
 while(<$CMD_READ>) {
  chomp($_);
  next if(!/psk/ || /#/);
  /psk=(.*)/;
  $psk_pass=$1;
 }
 close(CMD_READ);
 system("$wpa_cli -i $interface remove_network 0 &>/dev/null");
 system("$wpa_cli -i $interface flush &>/dev/null");
 system("$wpa_cli -i $interface add_network 0 &>/dev/null");
 system("$wpa_cli -i $interface set_network 0 ssid '\"$ssid\"' &>/dev/null");
 system("$wpa_cli -i $interface set_network 0 psk $psk_pass &>/dev/null");
 system("$wpa_cli -i $interface enable_network 0 &>/dev/null");
 system("$wpa_cli -i $interface save_config &>/dev/null");
 print $response;
}

###############################################
#              Apply Bootloader               #
###############################################
sub apply_bootloader () {
 my $no_reboot = shift;
 $ENV{COPY_ONLY_FILES}=$bootloader_config_file;
 system("$boot_loader_bin");
 return if($no_reboot);
 &reboot();
}

###############################################
#               Reboot function               #
###############################################
sub reboot(@) {
 &process_pid("$pattern_generator.pl","kill");
 system("$reboot");
}

###############################################
#                Halt function                #
###############################################
sub halt(@) {
 system("$halt");
}

###############################################
#       Set Discovery Status function         #
###############################################
sub set_discoverable(@) {
 $status=$ARGV[1];
 &write_file($discoverable_disabled_file,"","DISABLED")  if(!$status); 
 unlink($discoverable_disabled_file)                      if($status);
}

###############################################
#          Set dtoverlay function             #
###############################################
sub set_dtoverlay(@) {
 my ($dtoverlay,$enabled)=split(":",$ARGV[1]);
 my $content="";
 $content="dtoverlay=$dtoverlay\n" if($enabled);
 my @row=split("\n",&read_from_file($bootloader_file));
 for(@row) {
  next if(/dtoverlay=$dtoverlay/);
  $content.="$_\n";
 }
 &write_file("$bootloader_file.tmp",$bootloader_file,$content);
 &apply_bootloader();
}

###############################################
#          Set boot config function           #
###############################################
sub set_boot_config(@) {
 my @boot_config=split("\\\\n",$ARGV[1]);
 my @row=split("\n",&read_from_file($bootloader_file));
 my $content="";
 for(@boot_config) { 
  my ($field,$value)=split("=",$_,2);
  next if($value eq "");
  $content.="$_\n";
 }
 foreach my $row (@row) {
  my $find=0;
  for(@boot_config) { 
   my ($field,$value)=split("=",$_,2);
   if($row=~/^$field=/) {
    $find=1;
    last;
   }
  }
  next if($find);
  $content.="$row\n";
 }
 &write_file("$bootloader_file.tmp",$bootloader_file,$content);
 &apply_bootloader();
}

###############################################
#         Set GPU Memory function             #
###############################################
sub set_gpu_memory(@) {
 $g_mem=$ARGV[1];
 # validation
 if($g_mem =~/^64$|^128$|^192$|^256$/) {
  my $content=&read_from_file($bootloader_file);
  $content=~s/\ngpu_mem=.*/\ngpu_mem=$g_mem/;
  &write_file("$bootloader_file.tmp",$bootloader_file,$content);
  &apply_bootloader();
 }
}

###############################################
#            Set CEA DMT function             #
###############################################
sub set_cea_dmt(@) {
 my $group_mode=$ARGV[1];
 &set_refresh($group_mode);
 &reboot();
}

###############################################
#            Set Refresh function             #
###############################################
sub set_refresh(@) {
 my ($group,$mode)=split(" ",$ARGV[1]);
 my $group_n="1";
 $group_n="2" if($group eq "DMT");
 # validation
 if($group =~/^CEA$|^DMT$/) {
  my $content=&read_from_file($bootloader_file);
  $content=~s/\nhdmi_group=.*/\nhdmi_group=$group_n/g;
  $content=~s/\nhdmi_mode=.*/\nhdmi_mode=$mode/g;
  &write_file("$bootloader_file.tmp",$bootloader_file,$content);
  &apply_bootloader(1);
 }
}

###############################################
#           Set Hostname  function           #
###############################################
sub set_hostname(@) {
 $host_name=$ARGV[1];
 # validation
 if($host_name ne "") {
  open(CMD_HOSTNAME,"|$pkg --set_hostname");
  print CMD_HOSTNAME $host_name;
  close(CMD_HOSTNAME);
 }
}

###############################################
#          Set Output Range Function          #
###############################################
sub set_output_range(@) {
 $o_range=$ARGV[1];
 # validation
 if($o_range =~/^0$|^1$|^2$|^3$|^4$/) {
  my $content=&read_from_file($bootloader_file);
  $content=~s/\nhdmi_pixel_encoding=.*/\nhdmi_pixel_encoding=$o_range/g;
  &write_file("$bootloader_file.tmp",$bootloader_file,$content);
  &apply_bootloader();
 }
}

###############################################
#          Set Output Range Function          #
###############################################
sub set_scaling_governor(@) {
 %found_scal=();
 $scal=$ARGV[1];
 $all_scal=&read_from_file("$scaling_available_file");
 chomp($all_scal);
 @el_scal=split(" ",$all_scal);
 for(@el_scal) {
  $found_scal{$_}=1;
 }
 # validation
 if($found_scal{$scal}) {
  ($scaling_file_perl=$scaling_file)=~s/\//\//g;
  my $content=&read_from_file($rcPGenerator_default_file);
  $content=~s/.*SCALING_GOVERNOR.*/SCALING_GOVERNOR=\"$scal\"/;
  $content="SCALING_GOVERNOR=\"$scal\"" if($content !~/.*SCALING_GOVERNOR.*/);
  &write_file("$rcPGenerator_default_file.tmp",$rcPGenerator_default_file,$content);
  &write_file($scaling_file,$scaling_file,$scal);
 }
}

###############################################
#            Set Net To Use Function          #
###############################################
sub set_net_to_use(@) {
 my $net_start=$ARGV[1];
 my $net_subclass=$ARGV[2];
 my $net_to_use=$ARGV[3];
 my @subclass=split(",",$net_subclass);
 # change pand default file
 open(DEFAULT_PAND_FILE,">$pand_default_file");
 print DEFAULT_PAND_FILE "PAND_NET=\"$net_start.$net_to_use.$subclass[1]\"";
 close(DEFAULT_PAND_FILE);
 # change rcPGenerator config file
 my $content=&read_from_file($rcPGenerator_default_file);
 $content=~s/.*AP_NET=.*/AP_NET=\"$net_start.$net_to_use.$subclass[0]\"/;
 $content=~s/.*PAND_NET=.*/PAND_NET=\"$net_start.$net_to_use.$subclass[1]\"/;
 $content=~s/.*USB_NET=.*/USB_NET=\"$net_start.$net_to_use.$subclass[2]\"/;
 $content=~s/.*DIRECT_NET=.*/DIRECT_NET=\"$net_start.$net_to_use.$subclass[3]\"/ if($subclass[3] ne "");
 &write_file("$rcPGenerator_default_file.tmp",$rcPGenerator_default_file,$content);
 # reboot
 &reboot();
}

###############################################
#       Open iptables For LS Function         #
###############################################
sub open_iptables_for_ls(@) {
 my $ip_ls=$ARGV[1];
 my $port_ls=$ARGV[2];
 my ($found,$ip_is_not_local) = (0,0);
 # validation
 return "" if($ip_ls eq "" || $port_ls eq "");
 open(IP,"$ip route get $ip_ls|");
 while(<IP>) {
  if(/ via /) {
   $ip_is_not_local=1;
   last;
  }
 }
 close(IP);
 return "" if($ip_is_not_local);
 system("$iptables -C OUTPUT -p tcp -d $ip_ls --dport $port_ls -j ACCEPT 2>/dev/null");
 return if(!$?);
 system("$iptables -I OUTPUT -p tcp -d $ip_ls/32 --dport $port_ls -j ACCEPT");
}

###############################################
#       Set PGenerator Conf Function          #
###############################################
sub set_pgenerator_conf (@) {
 my $var_to_set = $ARGV[1];
 my $value = $ARGV[2];
 my $content = "";
 return print $error_response if($var_to_set =~/^(ip_pattern|^port_pattern)$/);
 open(CONF,"$pattern_conf");
 while(<CONF>) {
  next if (/^$var_to_set=/);
  $content.=$_;
 }
 chomp($content);
 $content.="\n$var_to_set=$value" if($value ne "");
 &write_file("$pattern_conf.tmp","$pattern_conf","$content\n");
 print $ok_response;
}

###############################################
#             Set Plugin Function             #
###############################################
sub set_plugin (@) {
 my $f_tmp_name = $ARGV[1];
 my $f_name = $ARGV[2];
 my $f_where = $ARGV[3];
 my $script = $ARGV[4];
 my $ctx = Digest::MD5->new;
 open(PLUGIN,"<:raw",$f_tmp_name);
 $ctx->addfile(*PLUGIN);
 close(PLUGIN);
 my $digest = $ctx->hexdigest;
 return print $error_response if(!$plugin_permitted{$digest});
 return print $error_response if($f_name !~/$plugin_archive_file/);
 system("$tar zxf $f_tmp_name -C $upload_tmp_dir 2>/dev/null");
 return print $error_response if($? != 0);
 chdir("$plugin_dir") || return print $error_response;
 open(CONF,"$plugin_conf_file");
 while(<CONF>) {
  chomp($_);
  $_=~s/\r//g;
  $do_reboot=1        if(/^reboot=yes/);
  $do_bootloader=1    if(/^bootloader=yes/);
  $plugin_name=$1 if(/^name=(.*)/);
 }
 close(CONF);
 if(-f "$script") {
  system("./$script &>/dev/null");
  return print $error_response if($? != 0);
 }
 chdir($shared_dir);
 rmtree($plugin_dir) || return print $error_response;
 rename($f_tmp_name,&get_destination($f_where)."/$plugin_name") if($script eq "install.sh");
 unlink("$f_tmp_name")                                          if($script eq "uninstall.sh");
 &apply_bootloader(1)  if($do_bootloader);
 &reboot()             if($do_reboot);
 print $ok_response;
}

###############################################
#             Pkg Update Function             #
###############################################
sub bash_cmd(@) {
 my $cmd = $ARGV[1];
 my $argument = $ARGV[2];
 my $ris_cmd = "";
 if($cmd eq "PKG_UPDATE") {
  if (`$pkg --check_for_update=all --no_restart 2>/dev/stderr` =~/need to be updated/) {
   system("$setsid $pkg --check_for_update=all --update -force_answer=n --skip_installed_from_check 1>/dev/stderr");
   print STDERR "The device will reboot, press enter to continue...";
   <STDIN>;
   print "REBOOT";
   &reboot();
  } else {
   print STDERR "No packages to update\n\n";
  }
 }
 system("$passwd $argument 1>/dev/stderr")                             if($cmd eq "CHANGE_PASSWORD");
 system("$perl -p -i -e \"s/$distro_name.*/$argument/\" $distro_conf") if($cmd eq "PKG_SUBSCRIBE");
}

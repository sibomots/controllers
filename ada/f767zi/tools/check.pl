#!/usr/bin/perl
# BSD 3-Clause License
# 
# Copyright (c) 2026, Jeff Wandling
# 
# Redistribution and use in source and binary forms, with or without
# modification, are permitted provided that the following conditions are met:
# 
# 1. Redistributions of source code must retain the above copyright notice, this
#    list of conditions and the following disclaimer.
# 
# 2. Redistributions in binary form must reproduce the above copyright notice,
#    this list of conditions and the following disclaimer in the documentation
#    and/or other materials provided with the distribution.
# 
# 3. Neither the name of the copyright holder nor the names of its
#    contributors may be used to endorse or promote products derived from
#    this software without specific prior written permission.
# 
# THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS"
# AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
# IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
# DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE
# FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL
# DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR
# SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER
# CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY,
# OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
# OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.

use strict;
use warnings;
use Socket;

my $port = 6000;

socket(my $sock, PF_INET, SOCK_DGRAM, getprotobyname('udp'))
    or die "socket: $!";
bind($sock, sockaddr_in($port, INADDR_ANY))
    or die "bind: $!";

print "Listening for Bifrost telemetry on UDP port $port...\n";

while (1) {
    my $data;
    my $from = recv($sock, $data, 1024, 0);
    unless (defined $from) {
        warn "recv: $!";
        next;
    }
    my ($from_port, $from_ip) = sockaddr_in($from);
    my $from_addr = inet_ntoa($from_ip);
    my $len = length($data);


    if ($len != 21) {
        printf "[%s:%d] %d bytes (expected 21) -- skipping decode\n",
            $from_addr, $from_port, $len;
        next;
    }

    # Matches bifrost-telemetry-wire_format.adb's big-endian layout:
    # 1 byte version, 4-byte seq, 4-byte uptime_ms, 2+2 byte ADC
    # placeholders, 8-byte tag.
    my ($version, $seq, $uptime_ms, $adc0, $adc1, $tag) =
        unpack("C N N n n A8", $data);

    printf "[%s:%d] Version=%d Seq=%u Uptime=%ums ADC0=%u ADC1=%u Tag=\"%s\"\n",
        $from_addr, $from_port, $version, $seq, $uptime_ms, $adc0, $adc1, $tag;
}


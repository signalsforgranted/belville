import math
import struct
from decimal import Decimal

from scapy.all import UDP, PcapReader, conf
from scapy.layers.inet import IP
from scapy.layers.inet6 import IPv6
from scapy.layers.l2 import Ether

# Stop scapy from parsing UDP 123 as NTP, it doesn't support NTPv5.
conf.layers.filter([Ether, IP, IPv6, UDP])


class Wynne:

    # Number of seconds between NTP Epoch (1900-01-01) and UNIX (1970-01-01)
    NTP_EPOCH_OFFSET = 2_208_988_800

    # Seconds to nanoseconds conversion
    NS = 1_000_000_000

    WITHIN_HOST = ('server_turnaround', 'server_rx_error', 'server_tx_error',
                   'client_tx_error', 'true_rtt')
    CROSS_HOST = ('forward_delay', 'reverse_delay')

    @staticmethod
    def percentile(values: list[int], p: float) -> int:
        """Nearest rank percentile, without interpolation
        :param values: Samples, already sorted
        :param p: The percentile needed, from 0 to 100
        """
        return values[max(1, math.ceil(p / 100 * len(values))) - 1]

    @staticmethod
    def comparable_clocks(samples: list[dict[str, int]]) -> bool:
        return bool(samples) and all(
            s['forward_delay'] > 0 and s['reverse_delay'] > 0 for s in samples
        )

    @staticmethod
    def ntp_to_unix_ns(timestamp: int) -> int:
        """Convert a Timestamp64 to nanoseconds since Unix Epoch"""
        seconds = (timestamp >> 32) - Wynne.NTP_EPOCH_OFFSET
        fraction = timestamp & 0xffff_ffff
        return seconds * Wynne.NS + ((fraction * Wynne.NS) >> 32)
    
    @staticmethod
    def extract_ntpv5_fields(payload: bytes):
        """Client cookie and timestamps from an NTPv5 header
        :param payload: The packet payload at application layer (minus IP/UDP header)
        :return: Tuple with (client cookie, receive timestamp, transmit timestamp)
        """
        # TODO: replace with ntp5-exp parsing
        # NTP packets are at _least_ 48 bytes, check that and the version
        if len(payload) < 48 or (payload[0] >> 3) & 0x07 != 5:
            return None
        return struct.unpack_from(">QQQ", payload, 24)
    
    @staticmethod
    def scan(path: str, port: int = 123):
        """Capture wire times and packet data from a single capture
        :param path: File path to the pcap file
        :param port: UDP port to filter (default: 123)
        :returns: Tuple with matching packets and duplicate count
        """
        seen: dict[int, dict] = {}
        duplicate = 0

        for packet in PcapReader(path):
            if UDP not in packet:
                continue
            udp = packet[UDP]
            fields = Wynne.extract_ntpv5_fields(bytes(udp.payload))
            if fields is None:
                continue

            record = seen.setdefault(fields[0], {})
            wire_ns = int(Decimal(packet.time) * Wynne.NS)

            if udp.dport == port:
                if 'to_server' in record:
                    record['poisoned'] = True
                    duplicate += 1
                record['to_server'] = wire_ns
                record['request'] = fields
            elif udp.sport == port:
                record['from_server'] = wire_ns
                record['response'] = fields
    
        return seen, duplicate

    @staticmethod
    def analyse(client: str, server: str, port: int = 123):
        """Analyse the packets,
        :param client: File path to the client pcap file
        :param server: File path to the server pcap file
        :param port: UDP port to filter (default: 123)
        :returns: Tuple with calculated sample data and total count of specific events
        """
        at_client, client_dupes = Wynne.scan(client, port)
        at_server, server_dupes = Wynne.scan(server, port)

        samples: list[dict[str, int]] = []
        lost_outbound = lost_return = unanswered = poisoned = capture_gaps = 0

        for cookie, c in at_client.items():
            s = at_server.get(cookie, {})
            if c.get('poisoned') or s.get('poisoned'):
                poisoned += 1
                continue
            if 'to_server' not in c: # client saw the response, missed the request
                capture_gaps += 1
                continue
            if not s: # never reached the server at all
                if 'from_server' in c:
                    capture_gaps += 1
                else:
                    lost_outbound += 1
                continue
            if 'to_server' not in s: # server received the response, missed the request
                capture_gaps += 1
                continue
            if 'from_server' not in s: # the server never replied
                unanswered += 1
                continue
            if 'from_server' not in c: # the reply never got back
                lost_return += 1
                continue
            t1, t4 = c['to_server'], c['from_server']
            t2, t3 = s['to_server'], s['from_server']
            claimed_t1 = Wynne.ntp_to_unix_ns(c['request'][2])
            _, claimed_t2, claimed_t3 = s['response']
            samples.append({
                't1': t1, # Useful for filtering out warmup
                'server_turnaround': t3 - t2,
                'server_rx_error': Wynne.ntp_to_unix_ns(claimed_t2) - t2,
                'server_tx_error': t3 - Wynne.ntp_to_unix_ns(claimed_t3),
                'client_tx_error': claimed_t1 - t1,
                'true_rtt': t4 - t1,
                'forward_delay': t2 - t1,
                'reverse_delay': t4 - t3,
            })
        counts = {
            'paired': len(samples),
            'lost_outbound': lost_outbound,
            'lost_return': lost_return,
            'unanswered': unanswered,
            'duplicates': client_dupes + server_dupes,
            'capture_gaps': capture_gaps + len(at_server.keys() - at_client.keys()),
            'poisoned': poisoned
        }
        return samples, counts

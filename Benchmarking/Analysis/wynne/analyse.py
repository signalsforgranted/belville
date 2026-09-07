import csv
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
                   'client_tx_error', 'client_rx_error', 'true_rtt', 'offset_error')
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
    def read_samples(path: str) -> dict[int, dict[str, int]]:
        """Timing and information recorded for each request by wynne
        :param path: File path to the CSV wynne produces
        :returns: Rows keyed by cookie
        """
        rows: dict[int, dict[str, int]] = {}
        with open(path, newline='') as fh:
            for row in csv.DictReader(fh):
              rows[int(row['cookie'])] = {k: int(v) for k, v in row.items()}
        return rows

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
    def analyse(client: str, server: str, port: int = 123, samples: str | None = None):
        """Analyse the packets,
        :param client: File path to the client pcap file
        :param server: File path to the server pcap file
        :param port: UDP port to filter (default: 123)
        :returns: Tuple with calculated sample data and total count of specific events
        """
        at_client, client_dupes = Wynne.scan(client, port)
        at_server, server_dupes = Wynne.scan(server, port)
        recorded_client = Wynne.read_samples(samples) if samples else {}

        samples: list[dict[str, int]] = []

        counts = {
            'paired': 0,
            'lost_outbound': 0,
            'lost_return': 0,
            'unanswered': 0,
            'parse_mismatches': 0,
            'poisoned': 0,
            'capture_gaps': 0
        }

        # TODO: Move this logic out separately, this is too big!
        for cookie, c in at_client.items():
            s = at_server.get(cookie, {})
            if c.get('poisoned') or s.get('poisoned'):
                counts['poisoned'] += 1
                continue
            if 'to_server' not in c: # client saw the response, missed the request
                counts['capture_gaps'] += 1
                continue
            if not s: # never reached the server at all
                if 'from_server' in c:
                    counts['capture_gaps'] += 1
                else:
                    counts['lost_outbound'] += 1
                continue
            if 'to_server' not in s: # server received the response, missed the request
                counts['capture_gaps'] += 1
                continue
            if 'from_server' not in s: # the server never replied
                counts['unanswered'] += 1
                continue
            if 'from_server' not in c: # the reply never got back
                counts['lost_return'] += 1
                continue
            t1, t4 = c['to_server'], c['from_server']
            t2, t3 = s['to_server'], s['from_server']
            claimed_t1 = Wynne.ntp_to_unix_ns(c['request'][2])
            _, claimed_t2, claimed_t3 = s['response']
            sample = {
                't1': t1,
                'server_turnaround': t3 - t2,
                'server_rx_error': Wynne.ntp_to_unix_ns(claimed_t2) - t2,
                'server_tx_error': t3 - Wynne.ntp_to_unix_ns(claimed_t3),
                'client_tx_error': claimed_t1 - t1,
                'true_rtt': t4 - t1,
                'forward_delay': t2 - t1,
                'reverse_delay': t4 - t3,
            }
            row = recorded_client.get(cookie)
            if row is not None:
                sample['client_rx_error'] = row['t4_ns'] - t4
                sample['offset_error'] = row['offset_ns'] - ((t2 - t1) + (t3 - t4)) // 2 # TODO: Can't we use this from
                claimed = ((row['t1_ns'], claimed_t1),
                           (row['t2_ns'], Wynne.ntp_to_unix_ns(claimed_t2)),
                           (row['t3_ns'], Wynne.ntp_to_unix_ns(claimed_t3)))
                # ±1 ns: wynne's raw clock reads versus the same instants round-tripped
                if any(abs(a - b) > 1 for a, b in claimed):
                    counts['parse_mismatches'] += 1

            samples.append(sample)

        counts['paired'] = len(samples)
        counts['capture_gaps'] += len(at_server.keys() - at_client.keys())
        counts['duplicates'] = client_dupes + server_dupes
        counts['samples_matched'] = len(recorded_client)

        return samples, counts

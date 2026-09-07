from argparse import ArgumentParser

from .analyse import Wynne

USAGE="""
wynne processes pcap data used to perform benchmarking and profiling of NTP implementations.
"""


def main() -> None:
    parser = ArgumentParser(description=USAGE)
    parser.add_argument('client', type=str,
                        help='Path to client packet capture')
    parser.add_argument('server', type=str,
                        help='Path to server packet capture')
    parser.add_argument('--samples', type=str, default=None,
                        help='CSV of query values recorded by the client')
    parser.add_argument('--port', type=int, required=False, default=123,
                        help='The server\'s listening UDP port (default: 123)')
    parser.add_argument('--warmup', type=int, default=0,
                        help='Seconds to discard at the start of the run')
    args = parser.parse_args()

    samples, counts = Wynne.analyse(args.client, args.server, args.port, args.samples)

    if not samples:
        raise SystemExit('No paired exchanges found, exiting!')
    
    generate_report(samples, counts, args.warmup)


def generate_report(samples: list[dict[str, int]], counts: dict[str, int], warmup: int) -> None:

    samples.sort(key=lambda s: s['t1'])
    if warmup:
        start = samples[0]['t1']
        samples = [s for s in samples if s['t1'] - start >= warmup * Wynne.NS]

    def spaced(value: int) -> str:
        return f'{value:,}'.replace(',', ' ')

    print('  '.join(f'{k} {spaced(v)}' for k, v in counts.items()))

    metrics = list(Wynne.WITHIN_HOST)
    if Wynne.comparable_clocks(samples):
        metrics += list(Wynne.CROSS_HOST)
    else:
        print('Cross-host metrics suppressed: No common time reference')

    for metric in metrics:
        values = sorted(s[metric] for s in samples if metric in s)
        if not values:
            continue
        cells = '  '.join(
            f'{name} {spaced(Wynne.percentile(values, p)):>12}'
            for name, p in (('p50', 50), ('p90', 90), ('p99', 99), ('max', 100))
        )
        suffix = '' if len(values) == len(samples) else f'  (n {spaced(len(values))})'
        print(f'{metric:>18}  {cells}  ns{suffix}')


if __name__ == '__main__':
    main()

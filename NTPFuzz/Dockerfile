FROM swift:6.2.1

WORKDIR /usr/src/app

COPY . .

RUN cd NTPFuzz && swift build -Xswiftc -sanitize=fuzzer,address -Xswiftc -g

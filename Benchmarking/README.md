# Wynne

Wynne is a tool kit for benchmarking NTP client and server, measuring the time of transmission and
receiving of packets both request and response to improve performance and reduce latency and jitter.

This compromises of a few subfolders:

* `Analysis/` - Python code which can analysis timestamps and packet data from pcaps and logs to produce data on 
* `Data/` - Folder for data on runs. Please don't commit anything in here to version control.
* `Client/` - An NTP client which uses Belville code to perform NTP queries and record data
* `Tools/` - Various scripts and configuration files to run tests.

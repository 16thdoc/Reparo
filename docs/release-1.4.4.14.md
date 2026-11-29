# Reparo 1.4.4.14

Windows registry reporting now discards the async stdin write's internal
System.Threading.Tasks.VoidTaskResult. Successful reporting no longer prints
that line. Error handling and the worker's existing time limits remain intact.

The native Linux runner does not use a .NET registry worker. It shares this
release's version, quote, and Enterprise-D art.

Release quote from Jean-Luc Picard in *Star Trek: The Next Generation*,
“Peak Performance” (1989). [Star Trek's official character guide](https://www.startrek.com/get-to-know)
quotes the line.

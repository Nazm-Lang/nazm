import std.stdio;

long fib(long n) {
    return n < 2 ? n : fib(n - 1) + fib(n - 2);
}

void main() {
    writeln(fib(35));
}

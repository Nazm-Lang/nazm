import std::io;

fn long fib(long n)
{
	return n < 2 ? n : fib(n - 1) + fib(n - 2);
}

fn void main()
{
	io::printfn("%d", fib(35));
}

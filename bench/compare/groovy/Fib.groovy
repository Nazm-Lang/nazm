import groovy.transform.CompileStatic

@CompileStatic
class Fib {
    static long fib(long n) { n < 2 ? n : fib(n - 1) + fib(n - 2) }

    static void main(String[] args) {
        println fib(35)
    }
}

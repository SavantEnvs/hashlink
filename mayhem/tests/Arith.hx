class Arith {
  static function main() {
    var a = Std.parseInt("123456"); var b = Std.parseInt("-77");
    Sys.println(a + b); Sys.println(Std.int(a / 7)); Sys.println(a % 1000); Sys.println(b % 10);
    var x:Int = 0x7fffffff; x++; Sys.println(x);
    Sys.println(Std.parseFloat("3.25") * 2);
    var f = 1.0; for (i in 0...10) f *= 1.5; Sys.println(Math.floor(f));
    Sys.println(StringTools.hex(255, 4)); Sys.println(Std.string([1,2,3].map(function(v) return v*v)));
  }
}

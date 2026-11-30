class Strs {
  static function main() {
    var s = "Hello, HashLink! éà€";
    Sys.println(s.toUpperCase()); Sys.println(s.toLowerCase()); Sys.println(s.length);
    Sys.println(s.indexOf("Link")); Sys.println(s.substr(7, 4)); Sys.println(s.split(",").join("|"));
    Sys.println(StringTools.urlEncode("a b&c=d/é")); Sys.println(StringTools.urlDecode("a%20b%26c"));
    var r = ~/([a-z]+)([0-9]+)/i; if (r.match("xx ABC123 yy")) Sys.println(r.matched(1) + ":" + r.matched(2) + "@" + r.matchedPos().pos);
    Sys.println(~/o/g.replace("foo boo", "0"));
    var b = haxe.io.Bytes.ofString("abc"); Sys.println(b.toHex());
    Sys.println(haxe.crypto.Base64.encode(haxe.io.Bytes.ofString("hashlink")));
  }
}

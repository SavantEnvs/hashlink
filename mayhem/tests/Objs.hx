enum Shape { Circle(r:Float); Rect(w:Int, h:Int); }
interface Named { function name():String; }
class Animal implements Named { var n:String; public function new(n) this.n = n; public function name() return n; public function speak() return "..."; }
class Dog extends Animal { override public function speak() return "Woof"; }
class Objs {
  static function area(s:Shape):Float return switch s { case Circle(r): 3 * r * r; case Rect(w, h): w * h; };
  static function main() {
    var a:Array<Animal> = [new Animal("cat"), new Dog("rex")];
    for (x in a) Sys.println(x.name() + " says " + x.speak());
    Sys.println(area(Circle(2)) + area(Rect(3, 4)));
    var m = new Map<String,Int>(); m.set("a", 1); m.set("b", 2); Sys.println(m.get("a") + m.get("b"));
    var o:Dynamic = {x: 1, y: "two"}; Sys.println(o.x + "/" + o.y + "/" + Reflect.fields(o).length);
    try { throw "boom"; } catch (e:String) Sys.println("caught " + e);
    var d = new Date(2020, 1, 29, 12, 30, 0); Sys.println(d.getFullYear() + "-" + (d.getMonth()+1) + "-" + d.getDate());
    Sys.println(Date.fromString("2021-03-04 05:06:07").getHours());
    var l = new haxe.ds.List<Int>(); l.add(5); l.push(6); Sys.println(l.length);
    var arr = [5, 3, 9, 1]; arr.sort(function(x, y) return x - y); Sys.println(arr);
  }
}

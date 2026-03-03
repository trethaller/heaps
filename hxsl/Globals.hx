package hxsl;
import h3d.mat.Texture;

abstract GlobalSlot<T>(Int) {
	public inline function new(name:String) {
		this = Globals.allocID(name);
	}
	public inline function toInt() {
		return this;
	}
	public inline function set( globals : Globals, v : T ) {
		globals.fastSet(toInt(), v);
	}
	public inline function get( globals : Globals ) : T {
		return globals.fastGet(toInt());
	}
}

class Globals {

	var map : Array<Dynamic>;
	var mat4 : Array<h3d.Matrix>;
	var buffers : Array<h3d.Buffer>;
	var channels : Array<Texture> = [];
	var maxChannels : Int;

	public function new() {
		map = new Array<Dynamic>();
		mat4 = new Array<h3d.Matrix>();
		buffers = new Array<h3d.Buffer>();
	}

	public function set( path : String, v : Dynamic ) {
		var id = allocID(path);
		fastSet(id, v);
	}

	public function get( path : String) : Dynamic {
		return map[allocID(path)];
	}

	public inline function fastSet( id : Int, v : Dynamic ) {
		map[id] = v;
		if( Std.isOfType(v, h3d.Matrix.MatrixImpl) )
			mat4[id] = v;
		if( Std.isOfType(v, h3d.Buffer) )
			buffers[id] = v;
	}

	public inline function fastGet( id : Int ) : Dynamic {
		return map[id];
	}

	public inline function fastGetMat4( id : Int ) : h3d.Matrix {
		return mat4[id];
	}

	public inline function fastGetBuffer( id : Int ) : h3d.Buffer {
		return buffers[id];
	}

	public inline function resetChannels() {
		maxChannels = 0;
	}

	public function allocChannelID( t : Texture ) {
		for( i in 0...maxChannels )
			if( channels[i] == t )
				return i;
		if( maxChannels == 1 << Ast.Tools.MAX_CHANNELS_BITS )
			throw "Too many unique channels";
		var i = maxChannels++;
		channels[i] = t;
		return i;
	}

	static var ALL : Array<String>;
	static var MAP : Map<String,Int>;
	#if heaps_mt_hxsl_cache
	static var idMutex = new sys.thread.Mutex();
	#end
	public static function allocID( path : String ) : Int {
		#if heaps_mt_hxsl_cache
		idMutex.acquire();
		#end
		if( MAP == null ) {
			MAP = new Map();
			ALL = [];
		}
		var id = MAP.get(path);
		if( id == null ) {
			id = ALL.length;
			ALL.push(path);
			MAP.set(path, id);
		}
		#if heaps_mt_hxsl_cache
		idMutex.release();
		#end
		return id;
	}
	public static function getIDName( id : Int ) : String {
		return ALL[id];
	}

}
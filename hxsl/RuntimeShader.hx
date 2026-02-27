package hxsl;

enum LinkMode {
	Default;
	Batch;
	Compute;
}

class TypeTag {
	public static inline var FLOAT = 0;
	public static inline var INT = 1;
	public static inline var TEXTURE_HANDLE = 2;
	public static inline var OTHER = 3;

	public static inline function encode(t:Ast.Type):Int {
		return switch (t) {
			case TFloat: FLOAT;
			case TInt: INT;
			case TTextureHandle: TEXTURE_HANDLE;
			default: OTHER;
		}
	}
}

class AllocParamList {
	public var length:Int;
	public var pos:#if hl hl.NativeArray<Int> #else haxe.ds.Vector<Int> #end;
	public var instance:#if hl hl.NativeArray<Int> #else haxe.ds.Vector<Int> #end;
	public var index:#if hl hl.NativeArray<Int> #else haxe.ds.Vector<Int> #end;
	public var typeTag:#if hl hl.NativeArray<Int> #else haxe.ds.Vector<Int> #end;
	public var globalGid:#if hl hl.NativeArray<Int> #else haxe.ds.Vector<Int> #end;
	public var items:Array<AllocParam>;

	public function new(params:Array<AllocParam>) {
		length = params.length;
		#if hl
		pos = new hl.NativeArray<Int>(length);
		instance = new hl.NativeArray<Int>(length);
		index = new hl.NativeArray<Int>(length);
		typeTag = new hl.NativeArray<Int>(length);
		globalGid = new hl.NativeArray<Int>(length);
		#else
		pos = new haxe.ds.Vector<Int>(length);
		instance = new haxe.ds.Vector<Int>(length);
		index = new haxe.ds.Vector<Int>(length);
		typeTag = new haxe.ds.Vector<Int>(length);
		globalGid = new haxe.ds.Vector<Int>(length);
		#end
		items = params;
		for (i in 0...length) {
			var p = params[i];
			pos[i] = p.pos;
			instance[i] = p.instance;
			index[i] = p.index;
			typeTag[i] = TypeTag.encode(p.type);
			globalGid[i] = (p.perObjectGlobal != null) ? p.perObjectGlobal.gid : -1;
		}
	}
}

class AllocParam {
	public var name : String;
	public var pos : Int;
	public var instance : Int;
	public var index : Int;
	public var type : Ast.Type;
	public var perObjectGlobal : AllocGlobal;
	public var next : AllocParam;
	public function new(name, pos, instance, index, type) {
		this.name = name;
		this.pos = pos;
		this.instance = instance;
		this.index = index;
		this.type = type;
	}
	public function clone( resetGID = false ) {
		var p = new AllocParam(name,pos,instance,index,type);
		if( perObjectGlobal != null ) p.perObjectGlobal = perObjectGlobal.clone(resetGID);
		if( next != null ) p.next = next.clone(resetGID);
		return p;
	}
}

class AllocGlobal {
	public var pos : Int;
	public var gid : Int;
	public var path : String;
	public var type : Ast.Type;
	public var next : AllocGlobal;
	public function new(pos, path, type) {
		this.pos = pos;
		this.path = path;
		this.gid = Globals.allocID(path);
		this.type = type;
	}
	public function clone( resetGID = false ) {
		var g = new AllocGlobal(pos, path, type);
		if( next != null ) g.next = next.clone(resetGID);
		if( resetGID ) g.gid = 0;
		return g;
	}
}

class RuntimeShaderData {
	public var kind : hxsl.Ast.FunctionKind;
	public var data : Ast.ShaderData;
	public var code : String;
	public var params : AllocParam;
	public var paramsSize : Int;
	public var globals : AllocGlobal;
	public var globalsSize : Int;
	public var textures : AllocParam;
	public var texturesCount : Int;
	public var buffers : AllocParam;
	public var bufferCount : Int;
	public var globalsHandleCount : Int;
	public var paramsHandleCount : Int;
	public var hasBindless : Bool;
	public var paramList : AllocParamList;
	public var textureList : AllocParamList;
	public var bufferList : AllocParamList;

	public function new() {
	}

	public function rebuildPackedLists() {
		paramList = listFromHead(params);
		textureList = listFromHead(textures);
		bufferList = listFromHead(buffers);
	}

	public static function listFromHead(head:AllocParam):AllocParamList {
		if (head == null)
			return null;
		var arr = [];
		var p = head;
		while (p != null) {
			arr.push(p);
			p = p.next;
		}
		return new AllocParamList(arr);
	}
}

class ShaderInstanceDesc {
	public var shader : SharedShader;
	public var bits : Int;
	public var index : Int;
	public function new(shader, bits) {
		this.shader = shader;
		this.bits = bits;
	}
}

class RuntimeShader {

	static var UID = 0;
	#if heaps_mt_hxsl_cache
	static var uidMutex = new sys.thread.Mutex();
	#end

	public var id : Int;
	public var vertex : RuntimeShaderData;
	public var fragment : RuntimeShaderData;
	public var compute(get,set) : RuntimeShaderData;
	public var globals : Map<Int,Bool>;

	inline function get_compute() return vertex;
	inline function set_compute(v) return vertex = v;

	/**
		Signature of the resulting HxSL code.
		Several shaders with the different specification might still get the same resulting signature.
	**/
	public var signature : String;
	public var mode : LinkMode;
	public var spec : { instances : Array<ShaderInstanceDesc>, signature : String };

	public function new() {
		#if heaps_mt_hxsl_cache
		uidMutex.acquire();
		#end
		id = UID++;
		#if heaps_mt_hxsl_cache
		uidMutex.release();
		#end
	}

	public inline function hasBindless() : Bool {
		return vertex.hasBindless || (fragment != null && fragment.hasBindless);
	}

	public inline function hasGlobal( gid : Int ) {
		return globals.exists(gid);
	}

	public function getShaders() {
		return mode == Compute ? [compute] : [vertex, fragment];
	}

	public function getInputFormat( instance=false ) {
		var format : Array<hxd.BufferFormat.BufferInput> = [];
		for( v in vertex.data.vars )
			switch( v.kind ) {
			case Input:
				var isInst = false;
				if( v.qualifiers != null ) {
					for( q in v.qualifiers )
						if( q.match(PerInstance(_)) ) {
							isInst = true;
							break;
						}
				}
				if( isInst == instance )
					format.push({ name : v.name, type : hxd.BufferFormat.InputFormat.fromHXSL(v.type) });
			default:
			}
		return hxd.BufferFormat.make(format);
	}

}

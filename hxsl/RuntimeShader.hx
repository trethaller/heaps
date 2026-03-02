package hxsl;

enum LinkMode {
	Default;
	Batch;
	Compute;
}

#if !macro
@:generic class ParamsList<T> {
	public var container : #if (hl_ver >= version("1.14.0")) hl.CArray<T> #else Array<T> #end;
	public var length : Int;

	public function new(classType:Class<T>, array:Array<T>) {
		length = array.length;
		#if (hl_ver >= version("1.14.0"))
		container = hl.CArray.alloc(classType, length);
		for (i in 0...length) {
			container.unsafeSet(i, array[i]);
		}
		#else
		container = array;
		#end
	}

	inline public function get(index:Int):T {
		return container[index];
	}
}
#end

class AllocParam {
	public var perObjectGlobal : AllocGlobal;
	public var type : Ast.Type;
	public var instance : Int;
	public var pos : Int;
	public var index : Int;
	public var name : String;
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
	#if !macro
	public var paramsList : ParamsList<AllocParam>;
	#end
	public function new() {
	}

	#if !macro
	public function getParamsList() : ParamsList<AllocParam> {
		if( paramsList != null ) return paramsList;
		var arr = [];
		var p = params;
		while( p != null ) {
			arr.push(p);
			p = p.next;
		}
		paramsList = new ParamsList(AllocParam, arr);
		return paramsList;
	}
	#end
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

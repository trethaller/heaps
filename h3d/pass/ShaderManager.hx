package h3d.pass;

class ShaderManager {

	public static var STRICT = true;

	public var globals : hxsl.Globals;
	var shaderCache : hxsl.Cache;
	var currentOutput : hxsl.ShaderList;

	public function new(?output:Array<hxsl.Output>) {
		shaderCache = hxsl.Cache.get();
		#if flash
		shaderCache.constsToGlobal = true;
		#end
		globals = new hxsl.Globals();
		currentOutput = new hxsl.ShaderList(null);
		setOutput(output);
	}

	public function setOutput( ?output : Array<hxsl.Output> ) {
		if( output == null ) output = [Value("output.color")];
		currentOutput.s = shaderCache.getLinkShader(output);
	}

	@:noDebug
	function fillRec( v : Dynamic, type : hxsl.Ast.Type, out : #if hl hl.BytesAccess<hl.F32> #else h3d.shader.Buffers.ShaderBufferData #end, pos : Int ) {
		switch( type ) {
		case TInt:
			out[pos] = v;
			return 1;
		case TFloat:
			out[pos] = v;
			return 1;
		case TVec(n, _):
			var v : h3d.Vector = v;
			out[pos++] = v.x;
			out[pos++] = v.y;
			switch( n ) {
			case 3:
				out[pos++] = v.z;
			case 4:
				out[pos++] = v.z;
				out[pos++] = v.w;
			}
			return n;
		case TMat4:
			var m : h3d.Matrix = v;
			out[pos++] = m._11;
			out[pos++] = m._21;
			out[pos++] = m._31;
			out[pos++] = m._41;
			out[pos++] = m._12;
			out[pos++] = m._22;
			out[pos++] = m._32;
			out[pos++] = m._42;
			out[pos++] = m._13;
			out[pos++] = m._23;
			out[pos++] = m._33;
			out[pos++] = m._43;
			out[pos++] = m._14;
			out[pos++] = m._24;
			out[pos++] = m._34;
			out[pos++] = m._44;
			return 16;
		case TMat3x4:
			var m : h3d.Matrix = v;
			out[pos++] = m._11;
			out[pos++] = m._21;
			out[pos++] = m._31;
			out[pos++] = m._41;
			out[pos++] = m._12;
			out[pos++] = m._22;
			out[pos++] = m._32;
			out[pos++] = m._42;
			out[pos++] = m._13;
			out[pos++] = m._23;
			out[pos++] = m._33;
			out[pos++] = m._43;
			return 12;
		case TMat3:
			var m : h3d.Matrix = v;
			out[pos++] = m._11;
			out[pos++] = m._21;
			out[pos++] = m._31;
			out[pos++] = 0;
			out[pos++] = m._12;
			out[pos++] = m._22;
			out[pos++] = m._32;
			out[pos++] = 0;
			out[pos++] = m._13;
			out[pos++] = m._23;
			out[pos++] = m._33;
			out[pos++] = 0;
			return 12;
		case TArray(TVec(4,VFloat), SConst(len)):
			var v : Array<h3d.Vector> = v;
			for( i in 0...len ) {
				var n = v[i];
				if( n == null ) break;
				out[pos++] = n.x;
				out[pos++] = n.y;
				out[pos++] = n.z;
				out[pos++] = n.w;
			}
			return len * 4;
		case TArray(TMat3x4, SConst(len)):
			var v : Array<h3d.Matrix> = v;
			for( i in 0...len ) {
				var m = v[i];
				if( m == null ) break;
				out[pos++] = m._11;
				out[pos++] = m._21;
				out[pos++] = m._31;
				out[pos++] = m._41;
				out[pos++] = m._12;
				out[pos++] = m._22;
				out[pos++] = m._32;
				out[pos++] = m._42;
				out[pos++] = m._13;
				out[pos++] = m._23;
				out[pos++] = m._33;
				out[pos++] = m._43;
			}
			return len * 12;
		case TArray(TFloat, SConst(len)):
			var v : Array<Float> = v;
			var size = 0;
			var count = v.length < len ? v.length : len;
			for( i in 0...count )
				out[pos++] = v[i];
			return len;
		case TArray(t, SConst(len)):
			var v : Array<Dynamic> = v;
			var size = 0;
			for( i in 0...len ) {
				var n = v[i];
				if( n == null ) break;
				size = fillRec(n, t, out, pos);
				pos += size;
			}
			return len * size;
		case TStruct(vl):
			var tot = 0;
			for( vv in vl )
				tot += fillRec(Reflect.field(v, vv.name), vv.type, out, pos + tot);
			return tot;
		default:
			throw "assert " + type;
		}
		return 0;
	}

	function shaderInfo( shaders : hxsl.ShaderList, path : String ) {
		var name = path.split(".").pop();
		while( shaders != null ) {
			var inst = @:privateAccess shaders.s.instance;
			for( v in inst.shader.vars )
				if( v.name == name )
					return shaders.s.toString();
			shaders = shaders.next;
		}
		return "(not found)";
	}

	inline function getPtr( data : h3d.shader.Buffers.ShaderBufferData ) {
		#if hl
		return (hl.Bytes.getArray((cast data : Array<Single>)) : hl.BytesAccess<hl.F32>);
		#else
		return data;
		#end
	}

	public function getGlobalParam( p : hxsl.RuntimeShader.AllocParam, shaders : hxsl.ShaderList) {
		var v : Dynamic = globals.fastGet(p.perObjectGlobal.gid);
		if( v == null ) throw "Missing global value " + p.perObjectGlobal.path+" for shader "+shaderInfo(shaders,p.perObjectGlobal.path);
		if( p.type.match(TChannel(_)) )
			return v.texture;
		return v;
	}

	public inline function getParamValue( p : hxsl.RuntimeShader.AllocParam, shaders : hxsl.ShaderList, opt = false ) : Dynamic {
		if( p.perObjectGlobal != null )
			return getGlobalParam(p, shaders);
		var si = shaders;
		var n = p.instance;
		while( --n > 0 ) si = si.next;
		var v = si.s.getParamValue(p.index);
		if( v == null && !opt ) throw "Missing param value " + si.s + "." + p.name;
		return v;
	}

	public function fillGlobals( buf : h3d.shader.Buffers, s : hxsl.RuntimeShader ) {
		inline function fill(buf:h3d.shader.Buffers.ShaderBuffers, s:hxsl.RuntimeShader.RuntimeShaderData) {
			var g = s.globals;
			var ptr = getPtr(buf.globals);
			while( g != null ) {
				var v = globals.fastGet(g.gid);
				if( v == null ) {
					if( g.path == "__consts__" ) {
						fillRec(s.consts, g.type, ptr, g.pos);
						g = g.next;
						continue;
					}
					throw "Missing global value " + g.path;
				}
				fillRec(v, g.type, ptr, g.pos);
				g = g.next;
			}
		}
		fill(buf.vertex, s.vertex);
		fill(buf.fragment, s.fragment);
	}

	static var counter = new Map<String, Int>();

	public function fillParams( buf : h3d.shader.Buffers, s : hxsl.RuntimeShader, shaders : hxsl.ShaderList ) {
		inline function fastFill(tag: String, buf:h3d.shader.Buffers.ShaderBuffers, s:hxsl.RuntimeShader.RuntimeShaderData) {
			var i = shaders;
			var offset = 0;
			while(i != null) {
				offset += i.s.fillParams(buf, s.paramMap, offset);
				i = i.next;
			}
		}

		var curInstance = -1;
		var curInstanceValue = null;
		function getInstance( index : Int ) {
			if( curInstance == index )
				return curInstanceValue;
			var si = shaders;
			curInstance = index;
			while( --index > 0 ) si = si.next;
			curInstanceValue = si.s;
			return curInstanceValue;
		}
		function fill(tag: String, buf:h3d.shader.Buffers.ShaderBuffers, s:hxsl.RuntimeShader.RuntimeShaderData) {
			var p = s.params;
			var ptr = getPtr(buf.params);

			// if(s.perObjGlobals != null) {
			// 	for(p in s.perObjGlobals) {
			// 		var v = getParamValue(p, shaders);
			// 		fillRec(v, p.type, ptr, p.pos);
			// 	}
			// }
		
			while( p != null ) {
				if( p.perObjectGlobal == null ) {
					if( p.type == TFloat ) {
						var i = getInstance(p.instance);
						ptr[p.pos] = i.getParamFloatValue(p.index);
						// trace(tag, i, p.name, ptr[p.pos], p.type, p.index, p.pos);
						p = p.next;
						continue;
					}
					var v = getInstance(p.instance).getParamValue(p.index);
					if( v == null ) throw "Missing param value " + curInstanceValue + "." + p.name;
					fillRec(v, p.type, ptr, p.pos);
					// trace(tag, getInstance(p.instance), p.name, v, p.type, p.index, p.pos);
				} else {
					var v = getParamValue(p, shaders);
					fillRec(v, p.type, ptr, p.pos);
				}
				p = p.next;
			}
			
			var tid = 0;
			var p = s.textures;
			while( p != null ) {
				var t : Dynamic = getParamValue(p, shaders, !STRICT);
				if( p.pos < 0 ) {
					// is array !
					var arr : Array<h3d.mat.Texture> = t;
					for( i in 0...-p.pos )
						buf.tex[tid++] = arr[i];
				} else
					buf.tex[tid++] = t;
				p = p.next;
			}
			var p = s.buffers;
			var bid = 0;
			while( p != null ) {
				var b : h3d.Buffer = getParamValue(p, shaders, !STRICT);
				buf.buffers[bid++] = b;
				p = p.next;
			}
		}

		fill("vert", buf.vertex, s.vertex);
		fill("frag", buf.fragment, s.fragment);

		if(s.vertex.paramMap != emptyParams) {
			fastFill("vert", buf.vertex, s.vertex);
			fastFill("frag", buf.fragment, s.fragment);
		}
	}

	static public function dumpLog() {
		var g = [for(s=>v in counter.keyValueIterator()) { s: s, v: v }];
		// lib.Extensions.ArrayExtensions.sortAsc(g, g -> g.v);
		trace(g);
	}

	var emptyParams : Array<Int> = [];
	function calcParamMap(shaders : hxsl.ShaderList, s: hxsl.RuntimeShader) {
		// var curInstance = -1;
		// var curInstanceValue = null;
		function getInstance( index : Int ) {
			// if( curInstance == index )
			// 	return curInstanceValue;
			var si = shaders;
			// curInstance = index;
			while( --index > 0 ) si = si.next;
			// curInstanceValue = si.s;
			return si;
		}

		var shOffsets : Array<Int> = [];
		var emptyMap = null;
		{
			var si = shaders;
			var offset = 0;
			var idx = 0;
			while(si != null) {
				shOffsets[idx++] = offset;
				var nparams = si.s.fillParams(null, null, offset);
				if(nparams < 0) {
					// Found a dynamic shader in the list, fallback to dynamic fillParams
					s.vertex.paramMap = emptyParams;
					s.fragment.paramMap = emptyParams;
					return;
				}

				offset += nparams;
				si = si.next;
			}

			emptyMap = [for(i in 0...offset) -1];
		}

		function mapParams(tag: String, s:hxsl.RuntimeShader.RuntimeShaderData) {
			var p = s.params;
			var pmap = emptyMap.copy();
			var count = 0;
			

			while(p != null) {
				if(p.perObjectGlobal != null) {
					if(s.perObjGlobals == null)
						s.perObjGlobals = [];
					s.perObjGlobals.push(p);
				}
				else {
					var i = getInstance(p.instance);
					if(i != null && p.index >= 0) {
						if(p.instance > shOffsets.length)
							throw "!";
						var soffset = shOffsets[p.instance-1];
						var idx = soffset + p.index;
						//trace(tag, i, p.name, soffset, p.index);
						// while(idx > pmap.length)
						// 	pmap.push(-1);
						if(idx >= pmap.length)
							throw "!";
						pmap[idx] = p.pos;
					}
					else
						throw "unknown param";
				}
				p = p.next;
			}
			s.paramMap = pmap;

			//trace(tag, "-- " + pmap);
		}

		mapParams("vert", s.vertex);
		mapParams("frag", s.fragment);

		trace("---- Optimized " + s.signature);
	}

	public function compileShaders( shaders : hxsl.ShaderList, batchMode : Bool = false ) {
		globals.resetChannels();
		for( s in shaders ) s.updateConstants(globals);
		currentOutput.next = shaders;
		var s = shaderCache.link(currentOutput, batchMode);

		if(s.vertex.paramMap == null)
			calcParamMap(shaders, s);

		currentOutput.next = null;
		return s;
	}

}

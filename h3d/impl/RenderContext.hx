package h3d.impl;

#if !macro
class RenderContext {

	public static var STRICT = true;

	public var engine : h3d.Engine;
	public var time : Float;
	public var elapsedTime : Float;
	public var frame : Int;
	public var textures : h3d.impl.TextureCache;
	public var globals : hxsl.Globals;
	public var shaderBuffers = new h3d.shader.Buffers();

	function new() {
		engine = h3d.Engine.getCurrent();
		frame = 0;
		time = 0.;
		elapsedTime = 1. / hxd.System.getDefaultFrameRate();
		textures = new h3d.impl.TextureCache();
		globals = new hxsl.Globals();
	}

	public function setCurrent() {
		inst = this;
	}

	public function clearCurrent() {
		if( inst == this )
			inst = null;
		else
			throw "Context has changed";
	}

	public function dispose() {
		textures.dispose();
	}

	public static inline function fillIntParam( v:Int, pos: Int, out : hxsl.Shader.ShaderParamBuffer ){
		#if js
		var view = new hxd.impl.TypedArray.Uint32Array(out.buffer);
		view[pos] = v;
		#else
		out[pos] = haxe.io.FPHelper.i32ToFloat(v);
		#end
	}

	static inline function fillMat4( m : h3d.Matrix, out : hxsl.Shader.ShaderParamBuffer, pos : Int ) {
		out[pos++] = m._11; out[pos++] = m._21; out[pos++] = m._31; out[pos++] = m._41;
		out[pos++] = m._12; out[pos++] = m._22; out[pos++] = m._32; out[pos++] = m._42;
		out[pos++] = m._13; out[pos++] = m._23; out[pos++] = m._33; out[pos++] = m._43;
		out[pos++] = m._14; out[pos++] = m._24; out[pos++] = m._34; out[pos++] = m._44;
	}

	public static function fillRec( v : Dynamic, type : hxsl.Ast.Type, out : hxsl.Shader.ShaderParamBuffer, pos : Int ) : Int {
		switch( type ) {
		case TInt:
			fillIntParam(Std.int(v), pos, out);
			return 1;
		case TFloat:
			out[pos] = v;
			return 1;
		case TVec(4, _):
			var v : hxsl.Types.Vec4 = v;
			out[pos++] = v.x;
			out[pos++] = v.y;
			out[pos++] = v.z;
			out[pos++] = v.w;
			return 4;
		case TVec(n, _):
			var v : hxsl.Types.Vec = v;
			out[pos++] = v.x;
			out[pos++] = v.y;
			if( n == 3 )
				out[pos++] = v.z;
			return n;
		case TMat4:
			fillMat4(v, out, pos);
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
			var v : Array<h3d.Vector4> = v;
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
		case TTextureHandle:
			var v : h3d.mat.TextureHandle = v;
			fillIntParam(v.handle.low, pos, out);
			fillIntParam(v.handle.high, pos + 1, out);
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

	public function getParamValue( p : hxsl.RuntimeShader.AllocParam, shaders : hxsl.ShaderList, opt = false ) : Dynamic {
		if( p.perObjectGlobal != null ) {
			var v : Dynamic = globals.fastGet(p.perObjectGlobal.gid);
			if( v == null ) throw "Missing global value " + p.perObjectGlobal.path+" for shader "+shaderInfo(shaders,p.perObjectGlobal.path);
			if( p.type.match(TChannel(_)) )
				return v.texture;
			return v;
		}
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
			var hid = s.paramsHandleCount;
			while( g != null ) {
				var v : Dynamic = globals.fastGet(g.gid);
				if( v == null )
					throw "Missing global value " + g.path;
				if ( g.type.match(TTextureHandle) )
					buf.handles[hid++] = v;
				fillRec(v, g.type, ptr, g.pos);
				g = g.next;
			}
		}
		fill(buf.vertex, s.vertex);
		if( s.fragment != null ) fill(buf.fragment, s.fragment);
	}

	var tmpInstances = new Array<hxsl.Shader>();
	inline function getInstance( index : Int ) {
		return tmpInstances[index];
	}

	// var curInstance = -1;
	// var curInstanceValue = null;
	// inline function getInstance( index : Int ) {
	// 	// var curInstance = -1;
	// 	// var curInstanceValue = null;
	// }

	#if heaps_profileparams
	static var paramTimes : Map<String, { time: Float, count: Int }> = new Map();
	static var keyCache : Map<hxsl.RuntimeShader.AllocParam, String> = new Map();
	public static function printParamTimes() {
		var items = [for(k => v in paramTimes) { name: k, time: v.time, count: v.count }];
		items.sort((a, b) -> b.time > a.time ? 1 : -1);
		var totalTime = 0.0;
		for(item in items)
			totalTime += item.time;
		for(item in items) {
			trace('${item.name} : ${hxd.Math.fmt(item.time * 100 / totalTime)} % (${item.count})');
		}
	}
	#end

	function fill(buf:h3d.shader.Buffers.ShaderBuffers, s:hxsl.RuntimeShader.RuntimeShaderData, shaders : hxsl.ShaderList) {
		#if !macro
		inline function errorMissing(p: hxsl.RuntimeShader.AllocParam) {
			if( p.perObjectGlobal == null ) throw "Missing global value " + p.perObjectGlobal.path+" for shader "+shaderInfo(shaders,p.perObjectGlobal.path);
		}
		inline function getGlobal(p : hxsl.RuntimeShader.AllocParam) : Dynamic {
			var v : Dynamic = globals.fastGet(p.perObjectGlobal.gid);
			if( v == null ) errorMissing(p);
			return v;
		}

		#if heaps_profileparams
		var profStart = 0.0;
		inline function begin() {
			profStart = haxe.Timer.stamp();
		}
		inline function end(p : hxsl.RuntimeShader.AllocParam) {
			var endTime = haxe.Timer.stamp();
			var time = endTime - profStart;
			var key = keyCache.get(p);
			if( key == null ) {
				key = p.name + ":" + hxsl.Ast.Tools.toString(p.type);
				keyCache.set(p, key);
			}
			var pTime = paramTimes.get(key);
			if( pTime == null ) {
				pTime = { time: time, count: 1 };
				paramTimes.set(key, pTime);
			} else {
				pTime.time += time;
				pTime.count++;
			}
		}
		#else
		inline function begin() { }
		inline function end(p : hxsl.RuntimeShader.AllocParam) { }
		#end

		var p = s.params;
		var ptr = getPtr(buf.params);
		var hid = 0;
		while( p != null ) {
			begin();
			if( p.perObjectGlobal == null ) {
				var i = getInstance(p.instance);
				switch( p.type ) {
				case TTextureHandle:
					var v = i.getParamValue(p.index);
					if( v == null ) throw "Missing param value " + i + "." + p.name;
					buf.handles[hid++] = v;
				default:
				}
				i.writeParam(p.index, p.type, ptr, p.pos);
			} else {
				switch( p.type ) {
				case TMat4:
					var m = globals.fastGetMat4(p.perObjectGlobal.gid);
					if( m == null ) errorMissing(p);
					fillMat4(m, ptr, p.pos);
				default:
					var v = getGlobal(p);
					fillRec(v, p.type, ptr, p.pos);
				}
			}
			end(p);
			p = p.next;
		}
		var tid = 0;
		var p = s.textures;
		while( p != null ) {
			begin();
			if( p.perObjectGlobal == null ) {
			 	tid = getInstance(p.instance).fillTexture(p.index, p.type, buf.tex, tid);
			} else {
				if( p.pos < 0 ) {
					var arr : Array<h3d.mat.Texture> = getGlobal(p);
					for( i in 0...-p.pos )
						buf.tex[tid++] = arr[i];
				} else {
					var t : Dynamic = getGlobal(p);
					if( p.type.match(TChannel(_)) )
						t = t.texture;
					buf.tex[tid++] = t;
				}
			}
			end(p);
			p = p.next;
		}
		var p = s.buffers;
		var bid = 0;
		while( p != null ) {
			begin();
			if( p.perObjectGlobal == null ) {
				buf.buffers[bid++] = getInstance(p.instance).getBuffer(p.index);
			} else {
				var b : h3d.Buffer = globals.fastGetBuffer(p.perObjectGlobal.gid);
				if( b == null ) errorMissing(p);
				buf.buffers[bid++] = b;
				#if heaps_prefetch untyped $prefetch(b, 1); #end // will be needed soon for rendering 
			}
			end(p);
			p = p.next;
		}
		#end
	}

	static var totTime = 0.0;
	static var totBytes = 0;
	public function fillParams( buf : h3d.shader.Buffers, s : hxsl.RuntimeShader, shaders : hxsl.ShaderList, compute : Bool = false ) {
		#if !macro
		var startTime = haxe.Timer.stamp();

		{
			tmpInstances.resize(0);
			// Compute list has no linker shader.
			if( !compute ) tmpInstances.push(null);
			var s = shaders;
			while( s != null ) {
				var i = s.s;
				// #if heaps_prefetch untyped $prefetch(i, 0); #end
				tmpInstances.push(i);
				s = s.next;
			}
		}

		fill(buf.vertex, s.vertex, shaders);
		if( s.fragment != null ) fill(buf.fragment, s.fragment, shaders);


		var endTime = haxe.Timer.stamp();
		totTime += endTime - startTime;
		totBytes += (s.vertex.paramsSize + (s.fragment != null ? s.fragment.paramsSize : 0)) << 4;
		#end
	}

	static var inst : RenderContext;
	public static function get() return inst;
	public static inline function getType<T:RenderContext>( cl : Class<h3d.impl.RenderContext> ) {
		return Std.downcast(inst, cl);
	}

}
#end
package h3d.pass;

@:access(h3d.mat.Pass)
class Output {

	public var name(default, null) : String;
	var ctx : h3d.scene.RenderContext;
	var output : OutputShader;
	var globals(get, never) : hxsl.Globals;
	var defaultSort = new SortByMaterial().sort;

	inline function get_globals() return ctx.globals;

	public function new(name, ?output) {
		this.name = name;
		this.output = new OutputShader(output);
	}

	public function setContext( ctx ) {
		this.ctx = ctx;
	}

	public function dispose() {
	}

	function processShaders( p : h3d.pass.PassObject, shaders : hxsl.ShaderList ) {
		var p = ctx.extraShaders;
		while( p != null ) {
			shaders = ctx.allocShaderList(p.s, shaders);
			p = p.next;
		}
		return shaders;
	}

	@:access(h3d.scene)
	function setupShaders( passes : h3d.pass.PassList ) {
		var lightInit = false;
		inline function prepare( p : h3d.pass.PassObject ) {
			var shaders = p.pass.getShadersRec();
			shaders = processShaders(p, shaders);
			if( p.pass.enableLights && ctx.lightSystem != null ) {
				if( !lightInit ) {
					ctx.lightSystem.initGlobals(globals);
					lightInit = true;
				}
				shaders = ctx.lightSystem.computeLight(p.obj, shaders);
			}
			p.shaders = shaders;
		}

		inline function compile( p : h3d.pass.PassObject ) {
			p.shader = output.compileShaders(ctx.globals, p.shaders, p.pass.batchMode ? Batch : Default);
			var t = p.shader.fragment.textures;
			if( t == null || t.type.match(TArray(_)) )
				p.texture = 0;
			else {
				var t : h3d.mat.Texture = ctx.getParamValue(t, p.shaders, true);
				p.texture = t == null ? 0 : t.id;
			}
		}

		#if heaps_prefetch
		for( p in passes ) {
			prepare(p);
			var s = p.shaders;
			while(s != null) {
				untyped $prefetch(s.s, 0);
				s = s.next;
			}
		}
		for( p in passes )
			compile(p);
		#else
		for(p in passes) {
			prepare(p);
			compile(p);
		}
		#end
	}

	inline function log( str : String ) {
		ctx.engine.driver.log(str);
	}

	function drawObject( p : h3d.pass.PassObject ) {
		ctx.drawPass = p;
		if( ctx.useReverseDepth ) {
			p.pass.reverseDepthTest();
			ctx.engine.selectMaterial(p.pass);
			p.pass.reverseDepthTest();
		} else {
			ctx.engine.selectMaterial(p.pass);
		}
		p.obj.drawn = true;
		@:privateAccess p.obj.draw(ctx);
	}

	public static var onShaderError : Dynamic -> PassObject -> Void;

	#if heaps_prefetch
	inline function prefetch(p : h3d.pass.PassObject) {
		untyped $prefetch(p.next, 0);
		inline function prefetchParams(p : hxsl.RuntimeShader.AllocParam) {
			while(p != null) {
				untyped $prefetch(p, 0);
				p = p.next;
			}
		}
		var vs = p.shader.vertex;
		prefetchParams(vs.params);
		prefetchParams(vs.textures);
		prefetchParams(vs.buffers);

		var ps = p.shader.fragment;
		if(ps != null) {
			prefetchParams(ps.params);
			prefetchParams(ps.textures);
			prefetchParams(ps.buffers);
		}

		var s = p.shaders;
		while(s != null) {
			s.s.prefetch();
			s = s.next;
		}
	}
	public static var PREFETCH_AHEAD = 1;
	#end

	@:access(h3d.scene)
	public function draw( passes : h3d.pass.PassList, ?sort : h3d.pass.PassList -> Void ) {
		if( passes.isEmpty() )
			return;
		ctx.engine.driver.beginEvent(@:privateAccess passes.current.pass.name);
		#if sceneprof
		h3d.impl.SceneProf.begin('draw_${@:privateAccess passes.current.pass.name}', ctx.frame);
		#end

		ctx.setupTarget();
		setupShaders(passes);

		if( sort == null )
			defaultSort(passes);
		else
			sort(passes);

		var buf = ctx.shaderBuffers, prevShader = null;


		#if heaps_prefetch
		var prefetchPass = @:privateAccess passes.current;
		for( i in 0...PREFETCH_AHEAD ) {
			prefetchPass = prefetchPass.next;
			if( prefetchPass == null ) break;
		}
		#end

		for( p in passes ) {
			#if heaps_prefetch
			if(prefetchPass != null) {
				prefetch(prefetchPass);
				prefetchPass = prefetchPass.next;
			}
			#end
			#if sceneprof h3d.impl.SceneProf.mark(p.obj); #end
			ctx.globalPreviousModelView = p.obj.prevAbsPos ?? p.obj.absPos;
			ctx.globalModelView = p.obj.absPos;
			if( p.shader.hasGlobal(ctx.globalModelViewInverse_id.toInt()) )
				ctx.globalModelViewInverse = p.obj.getInvPos();
			if( prevShader != p.shader ) {
				prevShader = p.shader;
				if( onShaderError != null ) {
					try {
						ctx.engine.selectShader(p.shader);
					} catch(e : Dynamic) {
						onShaderError(e, p);
						continue;
					}
				} else {
					ctx.engine.selectShader(p.shader);
				}
				buf.grow(p.shader);
				ctx.fillGlobals(buf, p.shader);
				ctx.engine.uploadShaderBuffers(buf, Globals);
			}
			if( !p.pass.dynamicParameters ) {
				ctx.fillParams(buf, p.shader, p.shaders);
				ctx.engine.uploadInstanceShaderBuffers(buf);
			}
			drawObject(p);
		}
		ctx.engine.driver.endEvent();
		#if sceneprof h3d.impl.SceneProf.end(); #end
		ctx.nextPass();
	}
}
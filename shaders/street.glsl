// The same street continues between neighbouring panes. Coordinates are
// measured along the wall and above the snow, with depth out from the inn.
const vec3 powder = vec3(.653,.793,.957);
const vec3 ice = vec3(.263,.389,.624);
const vec3 pine = vec3(.035,.081,.149);
const vec3 oakTrim = vec3(.093,.067,.126);
const vec3 lanternGold = vec3(1.,.637,.198);

vec3 ridge(vec2 ray, vec2 farBank, float side) {
    vec2 sky = floor(ray*118.)/118.;
    float cloud = .5+.25*cos(sky.x*11.+side)+.25*sin(sky.x*16.+sky.y*26.);
    // Dusk gives way to indigo above the roofs. The moon stays fixed on the
    // northern horizon, using direction rather than a point on the glass.
    vec3 col = mix(vec3(.309,.365,.561), vec3(.025,.046,.157),
                   smoothstep(-.02,.52,sky.y+.087*cloud));
    col += vec3(.016,.044,.07)*cloud;
    if(sky.y>.19) {
        if(hash(sky)>.997) col+=vec3(.35,.426,.58);
        if(side>6.9) {
            vec2 lunar=sky-vec2(.127,.356);
            float radius=dot(lunar,lunar);
            col+=vec3(.156,.294,.444)/(1.+113.*radius);
            if(radius<.0028) col=vec3(.977,.95,.836);
        }
    }
    vec2 p = floor(farBank*5.)/5.;
    float crest = 6.4 + 3.2*sin(p.x*.155+side) + 2.1*cos(p.x*.31) + .57*sin(p.x*1.43);
    if (p.y<crest) col = mix(vec3(.182,.234,.383),ice,.67*step(crest-1.21+.62*sin(p.x*2.3),p.y));
    // The keep has a square, crenellated gate and tall copper spires.
    float x = mod(p.x+11.,34.)-17.;
    float ax = abs(x);
    float spire = abs(ax-3.75);
    vec3 stone = vec3(.129,.192,.322);
    if(ax<4. && p.y<7.7+step(.5,fract(x*1.28))*.45) col=stone;
    if(spire<1.12 && p.y<11.3) {
        col = stone*(1.-.14*step(.8,spire));
        if(p.y>8.4 && p.y<10. && spire<.19) col=vec3(.99,.761,.44);
    }
    float roof = 14.7-spire*2.39;
    if(p.y>=11. && p.y<roof) col = mix(vec3(.088,.125,.231),ice,step(roof-.47,p.y));
    if(p.y>14.4 && p.y<15.96 && spire<.12) col=stone;
    float flag=mod(x+3.75,7.5);
    if(ax<6. && flag<1.53 && abs(p.y-15.61-.19*sin(flag*3.-c.eye.w*2.1))<.38-.15*flag)
        col=vec3(.62,.223,.216);
    // A second bank of conifers veils the foot of the castle.
    float tree=floor(p.x/1.75);
    if(p.y < 4.6+2.1*hash(vec2(tree,side))-abs(mod(p.x,1.75)-.875)*3.6)
        col=vec3(.083,.137,.222)+.012*mod(tree,4.);
    return col;
}

// A covered passage leads into the back lane. Alternating rows of dressed
// stone and hanging pennants break up the timber fronts on the market side.
vec3 passage(vec3 behind, vec2 p, bool belfry) {
    float x=abs(p.x), y=p.y;
    float top=belfry?7.1:5.25;
    vec2 tile=p*vec2(1.37,2.94);
    tile.x+=.5*mod(floor(tile.y),2.);
    vec2 gap=abs(fract(tile)-.5);
    float block=hash(floor(tile));
    vec3 wall=vec3(.144,.191,.306)+block*.069-.063*step(.438,max(gap.x,gap.y));
    float roof=top+3.1-x;
    if(belfry && y>=top) {
        if(y>roof+.44) return behind;
        return y>roof+.14?powder:vec3(.057,.135,.208);
    }
    if(y>top-.1 && mod(p.x,1.)<.56) top+=.48;
    if(y>top) return behind;
    if(y>top-.12) return powder;
    if(abs(y-4.45)<.14) return ice*.61;
    if(belfry) {
        vec2 q=p-vec2(0.,5.674);
        float dial=length(q);
        if(dial<1.057) {
            if(dial>.929) return lanternGold*.8;
            if(dial>.73) return oakTrim;
            if((q.y>.0 && q.y<.61 && abs(q.x-.44*q.y)<.061) ||
               (q.x<.0 && q.x>-.53 && abs(q.y+q.x*.28)<.065))return oakTrim;
            return vec3(1.,.792,.392);
        }
    }
    float opening=length(vec2(x,max(y-1.76,0.)));
    if(opening<1.99) return behind*(.87-.19*x);
    if(opening<2.34) return wall*.61;
    if(abs(x-2.821)<.356 && y>2.28+.63*abs(x-2.821) && y<4.29)
        return abs(y-3.52)+abs(x-2.821)<.215?lanternGold:vec3(.622,.147,.195);
    return wall;
}

vec3 shop(vec3 col, vec2 p, float seed) {
    p=floor(p*22.)/22.;
    float lot=floor(p.x/7.);
    float variant=hash(vec2(lot,seed));
    float x=mod(p.x,7.)-3.5, ax=abs(x), y=p.y;
    float trade=mod(lot+seed,6.);
    if(trade==4. && abs(seed)!=3.) trade=1.;
    if(trade==4. || trade==0.) return passage(col,vec2(x,y),trade==4.);
    float width=variant<.21?2.19:3.08;
    float eave=3.83+1.31*variant+(trade==2.?.81:0.);
    float slope=trade==1.?.29:.74+.49*variant;
    float gable=eave+(width-ax)*slope;
    vec3 roof=mix(vec3(.082,.133,.234),vec3(.28,.102,.14),variant);
    float chimney=abs(x+width*.56);
    float top=eave+2.23+.74*variant;
    if(chimney<.298 && y<top) {
        col=vec3(.172,.134,.179);
        if(y>top-.14) col=powder;
        else if(y>top-.34) col=oakTrim;
    }
    if(y>top && y<top+3.65) {
        float u=y-top;
        float smoke=abs(x+width*.56-u*.46-.165*sin(4.*u-2.*c.eye.w+variant));
        col=mix(col,powder,(.321-.085*u)*(1.-smoothstep(.08,.32+.23*u,smoke)));
    }
    if(ax>width+.29 || y>gable+.25) return col;
    // The low roof over the smithy carries overlapping, snow-dusted slates.
    if(y>gable-(trade==1.?1.03:.31)) {
        if(y>gable-.02-.128*hash(vec2(p.x,seed))) return mix(ice,powder,step(gable+.09,y));
        float slate=fract(x*3.+.5*floor(y*4.));
        return roof*(.71+.21*step(.17,fract(y*4.))+.157*step(.13,slate));
    }
    if(ax>width) return col;
    vec3 plaster=mix(vec3(.183,.263,.412),vec3(.433,.261,.277),variant);
    col=plaster*(.71+.123*hash(floor(p*vec2(3.,7.)))+.067*step(0.,x));
    float beam=abs(mod(x+.625,1.25)-.625);
    if(ax>width-.19 || abs(y-eave)<.117 || abs(y-2.86)<.114 ||
       (beam<.07 && y>2.7) || (y>eave && abs((y-eave)-.79*ax)<.087)) col=oakTrim;
    if(y<.6) col=vec3(.128,.148,.234)+.047*hash(floor(p*vec2(1.9,3.)));
    if(y<.16+.118*hash(vec2(floor(p.x*3.),seed))) col=ice;
    // Planked door with a stone arch, step and a round brass handle.
    float arch=length(vec2(x,max(0.,y-1.43)));
    if(arch<.82) {
        col=oakTrim;
        if(arch<.649) col=vec3(.16,.11,.113)*(.87+.25*step(.088,fract(x*5.)));
        if(length(vec2(x-.427,y-.995))<.108) col=lanternGold;
        if(y<.16) col=powder;
    }
    // Each house has its own shutters, mullions and sash lights.
    float wx=ax-width*.62;
    vec2 w=abs(vec2(wx,y-1.57));
    bool lit=hash(vec2(lot,(x>=0.?1.:-1.)+seed))>.17;
    if(w.x<.891 && w.y<.813) col=roof;
    if(w.x>.62 && w.x<.928 && w.y<.749 && abs(w.y-.507)<.071) col=oakTrim;
    if(w.x<.62 && w.y<.802) {
        col=oakTrim;
        float divider=trade==5.?abs(w.x-.174):w.x;
        if(w.x<.513 && w.y<.683 && divider>.042 && w.y>.041)
            col=lit?mix(vec3(1.,.88,.48),vec3(.99,.437,.139),w.y):pine;
    }
    if(w.x<.725 && abs(y-.815)<.084) col=powder;
    if(lit) col+=vec3(.303,.121,.021)*max(0.,1.-dot(w,w)*.484);
    // Carved trade signs hang over the doors, with a small brass fixing
    // between the lintel and each painted emblem.
    if(y>2.02 && y<2.83 && ax<.482 && (trade==1. || trade==2.)) {
        vec2 signPoint=vec2(ax,y-2.411);
        float r=dot(signPoint,signPoint);
        if(ax<.031 && y>2.72) col=oakTrim;
        if(r<.121) {
            col=r>.084?oakTrim:(trade==1.?vec3(.041,.19,.229):vec3(.392,.092,.127));
            bool emblem=trade==1.?abs(ax+abs(signPoint.y)-.17)<.068:
                                    abs(ax-signPoint.y*.46)<.065 && r<.043;
            if(emblem) col=vec3(.95,.582,.225);
        }
    }
    vec2 attic=abs(vec2(ax-.57,y-eave+.687));
    if(attic.x<.381 && attic.y<.532) {
        col=oakTrim;
        if(attic.x<.29 && attic.y<.43 && attic.x>.043 && attic.y>.052) col=variant>.36?lanternGold:pine;
    }
    // A projecting loft door with a peaked lintel and crossed timbers.
    if(trade==5. && y>eave && ax<.55 && y-eave<1.41-.61*ax) {
        col=oakTrim;
        float dy=y-eave-.563;
        if(ax<.439 && abs(dy)<.456 && abs(abs(dy)-ax)>.066)
            col=mix(roof,ice,.275);
    }
    // Striped cloth awning with a scalloped edge weighed down by snow.
    if((trade==3. || trade==5.) && ax<width-.11 && y<2.94 && y>2.39+.1*abs(sin(x*6.5))) {
        col=mod(floor(x*2.),2.)==0.?vec3(.443,.387,.366):vec3(.377,.092,.132);
        if(y>2.741+.04*cos(x*7.)) col=powder;
    }
    if((trade==2. || trade==3.) && ax<.62 && y>eave) {
        vec2 point=vec2(x,y-eave-.904);
        float r=length(point);
        if(r<.531) col=r>.403 || ax<.061 || abs(point.y)<.058?oakTrim:(trade==2.?lanternGold:pine);
    }
    return col;
}

float cartPosition(float lot,float side) {
    return 5.75+3.5*hash(vec2(lot,side));
}

float traveller(float side) {
    return c.eye.w*1.58+side*7.;
}

// The road is a horizontal plane so wheel tracks and footprints stay
// on the street when the player leans over a sill.
vec3 lane(vec2 p,float side) {
    vec2 tile=floor(p*23.)/23.;
    float grain=hash(tile);
    float path=tile.y-6.1-.34*sin(tile.x*.45);
    float wheel=abs(abs(path)-.84+.038*grain);
    float rut=1.-smoothstep(.064,.194,wheel);
    vec2 stone=tile*vec2(1.75,2.9);
    stone.x+=.5*mod(floor(stone.y),2.);
    vec2 edge=abs(fract(stone)-.5);
    float cobble=.107*hash(floor(stone))-.072*step(.418,max(edge.x,edge.y));
    vec3 road=vec3(.096,.137,.23)+cobble;
    float melt=.30+.21*hash(floor(stone))+.14*sin(tile.x*1.64+tile.y)
               +.084*sin(tile.y*7.)+.12*grain;
    float bare=smoothstep(.57,.832,melt+rut*.359)*(1.-smoothstep(1.01,1.9,abs(path)));
    vec3 snow=mix(ice,powder,.136+.147*melt+.063*grain-.24*rut);
    vec3 col=mix(snow,road,bare);
    // Paired boot marks follow the edge of the cart ruts.
    float stepID=floor(tile.x*1.64);
    float track=3.44+.35*cos(tile.x*.89)+.16*mod(stepID,2.)+.06*hash(vec2(stepID,1.));
    vec2 shoe=vec2(fract(tile.x*1.64)-.48,(tile.y-track)*4.8);
    if(dot(shoe,shoe)<.16) col*=.69;
    // Contact shadows ground the props in the same projection.
    float axle=mod(tile.x+3.,15.)-cartPosition(floor((tile.x+3.)/15.),side);
    float lampX=mod(tile.x+5.,10.)-5.;
    float shoeX=mod(tile.x-traveller(side)+19.,38.)-19.;
    float shadow=max(0.,1.-.336*axle*axle-2.3*abs(tile.y-8.6));
    shadow+=max(0.,1.-1.7*shoeX*shoeX-3.*abs(tile.y-7.6));
    shadow+=max(0.,1.-2.2*lampX*lampX-2.65*abs(tile.y-4.));
    col*=1.-.44*shadow;
    vec2 pool=vec2(lampX-.78,tile.y-4.);
    // Broken streaks of amber reflected in wet snow below the lamps.
    float glow=1./(1.+dot(pool,pool)*.39);
    float streak=max(0.,1.-abs(pool.x+.27*(grain-.5))*2.5)*(.31+.69*bare);
    col+=vec3(.641,.267,-.052)*glow*(1.+streak);
    float windowX=abs(mod(tile.x,7.)-3.5)-1.91;
    col+=vec3(.317,.123,-.041)*max(0.,1.-.196*abs(tile.y-12.)-windowX*windowX*.611);
    return col;
}

vec3 fir(vec3 col,vec2 p,float seed) {
    p=floor(p*24.)/24.;
    float id=floor(p.x/12.);
    float v=hash(vec2(id,seed));
    float x=mod(p.x,12.)-1.-v*7.;
    float y=p.y-.12;
    float h=3.65+v*2.85;
    if(y<0. || y>h) return col;
    if(abs(x)<.126 && y<1.4) col=oakTrim;
    float level=(h-y)/h*5.;
    float fringe=fract(level);
    float width=(h-y)*.197+.37*fringe-.04+.104*hash(vec2(x,floor(level)));
    if(y>.57 && abs(x)<width) {
        float branch=fringe-.12*hash(vec2(floor(x*5.),id))+.16*abs(x);
        col=mix(pine,vec3(.056,.204,.262),.47*(1.-fringe));
        if(branch<.41) col=mix(ice,powder,step(branch,.19));
        if(v>.52 && branch>.621 && branch<.699 && fract(x*1.96+floor(level))<.133)
            col=lanternGold;
    }
    if(y<.16+.22*cos(2.*x) && abs(x)<1.32) col=powder;
    return col;
}

// Firewood by a merchant's handcart. The axle sits just above the snow.
vec3 cart(vec3 col,vec2 p, float side) {
    p=floor(p*31.)/31.;
    float lot=floor((p.x+3.)/15.);
    float x=mod(p.x+3.,15.)-cartPosition(lot,side), y=p.y;
    if(y<0. || abs(x)>2.25 || y>2.08) return col;
    vec3 timber=vec3(.284,.159,.134);
    if(mod(lot+side,3.)==0.) {
        vec2 log=p*vec2(2.8,3.16);
        log.x+=.5*mod(floor(log.y),2.);
        float section=length(fract(log)-.5);
        float height=1.42-.813*max(0.,abs(x)-.681)+.092*x;
        if(y<height) col=section>.411?oakTrim:mix(timber,vec3(.643,.392,.217),step(.165,section)*(.32+.68*hash(floor(log))));
        float crust=hash(floor(p*8.));
        if(abs(y-height)<.115+.075*crust || y<.053+.11*crust) col=powder;
        return col;
    }
    if(abs(x)<1.19 && y>.475 && y<1.61) {
        col=timber*(.82+.21*step(.09,fract(4.5*y)));
        if(abs(abs(x)-.935)<.094 || y<.561) col=oakTrim;
        if(y>1.431+.047*cos(8.*x)) col=powder;
    }
    if(x>1. && abs(y-.35*x-.23)<.064)col=oakTrim;
    vec2 q=vec2(x+.247,y-.65);
    float wheel=length(q);
    if(wheel<.655 && (wheel>.53 || min(abs(q.x),abs(q.y))<.037 || abs(abs(q.x)-abs(q.y))<.043))
        col=oakTrim;
    if(wheel<.115) col=vec3(.819,.515,.214);
    if(wheel>.541 && wheel<.687 && q.y>.433)col=ice;
    return col;
}

// A cloaked walker takes the opposite pavement. Motion is tied to world
// distance so the lantern continues bobbing in the next window.
vec3 walker(vec3 col, vec2 p, float side) {
    float phase=traveller(side);
    float x=mod(p.x-phase+19.,38.)-19., y=p.y;
    if(abs(x)>1.6 || y<0. || y>3.02) return col;
    float stepCycle=phase*4.63;
    float stride=.35*sin(stepCycle);
    y-=.054*abs(stride)*2.;
    vec3 cloak=side>0.?vec3(.473,.116,.151):vec3(.103,.298,.308);
    if(y<.78 && abs(abs(x)-abs(stride)*(.95-y))<.114) col=oakTrim;
    if(y>.51 && y<2.18 && abs(x+.16-.103*y)<.686-.223*y) {
        col=cloak*(x<-.12?.74:1.);
        if(y<.607 || abs(x-.17)<.026) col=mix(cloak,lanternGold,.55);
    }
    if(length(vec2(x,y-2.262)*vec2(1.,.84))<.381) col=cloak;
    if(x>.132 && abs(x-.263)<.141 && abs(y-2.23)<.214)col=vec3(.79,.493,.311);
    if(abs(y-1.68+.207*x)<.14 && x>.015 && x<.64)col=cloak*.69;
    if(abs(y-1.54)<.083 && x>.52 && x<.741)col=oakTrim;
    if(abs(y-1.987)<.084 && abs(x)<.338) col=vec3(.843,.533,.219);
    if(y>2.25 && y<2.319 && abs(x-.295)<.042) col=oakTrim;
    vec2 light=vec2(x-.668,y-1.125+.097*stride);
    if(abs(light.x)<.04 && light.y>.13 && light.y<.43)col=oakTrim;
    if(abs(light.x)<.167 && abs(light.y)<.265)col=oakTrim;
    if(abs(light.x)<.117 && abs(light.y)<.184)col=lanternGold;
    return col+vec3(.61,.263,.044)/(1.+21.*dot(light,light));
}

vec3 streetLamp(vec3 col, vec2 p, float seed) {
    p=floor(p*28.)/28.;
    float post=mod(p.x+5.,10.)-5.;
    float y=p.y;
    if(y<0.) return col;
    vec3 iron=vec3(.092,.11,.174);
    if(abs(post)<.091 && y<4.28)col=oakTrim;
    if(abs(post)<.26 && y<.7)col=iron;
    if(abs(y-3.47)<.079 && abs(post)<.174)col=lanternGold*.64;
    if(abs(post)<.214 && y>4.162 && y<4.57-1.25*abs(post))col=iron;
    if(abs(post)<.168 && abs(y-.71)<.066)col=lanternGold*.56;
    if(abs(post)<.45 && y<.228-.421*abs(post)+.079*post)col=mix(ice,powder,step(.102,y));
    if(abs(post-.425)<.679 && abs(y-4.11)<.113)col=y>4.13?powder:iron;
    if(post>.02 && post<.67 && abs(3.37+post-y)<.083)col=iron;
    vec2 lamp=vec2(post-.884,y-3.224);
    float x=abs(lamp.x);
    if(x<.042 && y>3.58 && y<4.1)col=iron;
    if(x<.334 && abs(lamp.y-.419)<.216-x*.503)col=lamp.y>.49-.4*x?powder:iron;
    if(x<.229 && lamp.y<-.37 && lamp.y>-.622+1.11*x)col=iron;
    if(x<.266+.073*lamp.y && abs(lamp.y)<.386) {
        col=iron;
        if(x<.205+.071*lamp.y && x>.021 && abs(lamp.y)<.293)col=vec3(1.,.917,.495);
    }
    float strength=.98+.062*sin(c.eye.w*4.+seed);
    return col+vec3(1.,.418,.043)*strength*.563/(1.+4.47*dot(lamp,lamp));
}

// Each depth has a stable grid of flakes in world space. A cell carries its
// own wind phase. Only the nearest layer reaches the glass.
float snowFlakes(vec2 p,float depth) {
    float t=c.eye.w;
    vec2 q=p*(1.128+.084*depth)+vec2(-.283*t+.202*sin(t*.78+depth),(.844+.139*depth)*t)+depth*4.1;
    vec2 id=floor(q);
    float k=hash(id);
    vec2 flake=fract(q)-vec2(.44+.28*k+.176*sin(1.49*t+32.*k),.2+.6*hash(id.yx+1.));
    float r=max(abs(flake.x),.849*abs(flake.y));
    return (1.-smoothstep(.012+.029*k,.026+.031*k,r))*(.37+.59*k);
}

// Snow collects only along the sill. Frost follows the actual arched
// opening, independent of camera motion and the street beyond it.
vec3 sill(vec3 col,vec2 uv) {
    vec3 local=pos-panes[0];
    for(int i=1;i<panes.length();++i) {
        vec3 delta=pos-panes[i];
        if(dot(delta.xz,delta.xz)<dot(local.xz,local.xz)) local=delta;
    }
    float x=abs(dot(local.xz,vec2(N.z,-N.x)));
    float edge=paneRadius-length(vec2(x,max(0.,local.y-paneSpring)));
    float crystals=hash(floor(uv*46.));
    float rim=1.-smoothstep(.0,.157,edge+.05*crystals);
    col=mix(col,powder,rim*(.31+.46*crystals));
    float bank=.075+.037*sin(uv.x*8.)+.019*crystals+.137*pow(min(1.,x/paneRadius),5.);
    float height=local.y-paneSill;
    if(height<bank) col=mix(ice,powder,smoothstep(-.004,bank,height));
    return col;
}

vec3 village(vec3 view) {
    vec3 across=cross(vec3(0.,1.,0.),N);
    float side=3.*N.x+7.*N.z;
    vec2 uv=vec2(dot(pos,across)+side*3.62,pos.y-roomFloor);
    vec2 ray=vec2(dot(-view,across),-view.y)/max(.066,dot(view,N));
    float ground=uv.y/max(.001,-ray.y);
    vec3 col=ground<35. ? lane(vec2(uv.x+ray.x*ground,ground),side)*.89
                        : ridge(ray,uv+ray*39.,side);
    if(ground>19.) col=mix(shop(col,uv+ray*19.,side+7.),ice,.31);
    if(ground>12.) col=shop(col,uv+ray*12.,side);
    if(ground>9.4) col=fir(col,uv+ray*9.4,side);
    if(ground>8.6) col=cart(col,uv+ray*8.6,side);
    if(ground>7.6) col=walker(col,uv+ray*7.6,side);
    col=mix(col,vec3(.215,.287,.521),.066);
    if(ground>7.) col=mix(col,powder,.54*snowFlakes(uv+ray*7.,7.));
    if(ground>4.) col=streetLamp(col,uv+ray*4.,side);
    if(ground>3.) col=mix(col,powder,.79*snowFlakes(uv+ray*3.,3.));
    col=mix(col,vec3(1.),snowFlakes(uv+ray*1.16,1.16));
    col=sill(col,uv);
    float f=max(0.,1.-abs(dot(N,view)));
    float glaze=.089+.189*f*f*f;
    return mix(col,tint.rgb,glaze);
}

cas;
caslib _all_ assign;

/* Mock train-station table standing in for the ESRI shapefile import
   (%shpimprt is an external macro, not part of this repo, and the
   original script needs the .shp/.shx/.dbf uploaded to the server
   filesystem first). Same shape as the shapefile-derived table the
   source script builds: stop_id + lat/long, here for six real
   Melbourne metro stations. */
data public.ptv_train_shp;
	length stop_id $6;
	input stop_id $ latitude longitude;
	datalines;
FSS001 -37.8183 144.9671
RMD002 -37.8136 144.9631
SSS003 -37.8076 144.9631
NME004 -37.8398 144.9463
CAM005 -37.8253 144.9793
RIC006 -37.8214 144.9927
;
run;

/* GEODIST distance calc factored into an FCMP function -- this is the
   real technique from the source script's getStation subroutine
   (PROC FCMP + GEODIST for a nearest-station lookup). The nearest-
   station scan itself uses a hash object + hash iterator in the
   calling DATA step rather than inside the FCMP subroutine: hash
   objects declared inside FCMP are a separate, equally documented
   SAS pattern, but this substitution was needed to work around a
   compatibility gap in Jenner's current PROC FCMP support. */
proc fcmp outlib=work.funcs.geo;
	function stationDistance(lat, long, slat, slong);
		return(geodist(lat, long, slat, slong));
	endsub;
run;
quit;

options cmplib=work.funcs;

Data public.stationIncident (promote=yes);
	length stop_id $6 best_id $6;
	if _n_ = 1 then do;
		declare hash h(dataset:"public.ptv_train_shp");
		declare hiter iter('h');
		rc = h.definekey('stop_id');
		rc = h.definedata('stop_id', 'latitude', 'longitude');
		rc = h.definedone();
	end;

	/* candidate incident locations clustered within ~300m of the mock
	   stations, same random-location-then-match logic as the source
	   script (which scattered points across metro Melbourne) */
	array clat[6] _temporary_ (-37.8183 -37.8136 -37.8076 -37.8398 -37.8253 -37.8214);
	array clon[6] _temporary_ (144.9671 144.9631 144.9631 144.9463 144.9793 144.9927);

	Do incident_id = 1 to 100;
		c = ceil(rand('UNIFORM')*6);
		lat = clat[c] + rand('UNIFORM', -0.003, 0.003);
		long = clon[c] + rand('UNIFORM', -0.003, 0.003);

		best_id = '0';
		best_dist = .;
		rc = iter.first();
		do while (rc = 0);
			d = stationDistance(lat, long, latitude, longitude);
			if best_dist = . or d < best_dist then do;
				best_dist = d;
				best_id = stop_id;
			end;
			rc = iter.next();
		end;

		if best_dist ^= . and best_dist < 0.5 then do;
			stop_id = best_id;
			distance = best_dist;
			output;
		end;
	end;
	keep incident_id lat long stop_id distance;
run;

proc print data=public.stationIncident(obs=20);
run;

proc sql;
	select count(*) as n_near_station from public.stationIncident;
quit;

// Distance to the whole connected region. The including shader provides
// region_at(), returning -1 outside the board.
float glass_edge(ivec2 cell, int region, vec2 local, float radius, float fillet) {
	ivec2 dir = ivec2(sign(local - 0.5));
	vec2 edge = min(local, 1.0 - local);
	bool horizontal = region_at(cell + ivec2(dir.x, 0)) != region;
	bool vertical = region_at(cell + ivec2(0, dir.y)) != region;
	if (horizontal && vertical) {
		vec2 d = radius - edge;
		return radius - length(max(d, 0.0)) - min(max(d.x, d.y), 0.0);
	}
	if (horizontal || vertical) {
		vec2 d = horizontal ? edge : edge.yx;
		// On either arm of an L, bend the edge around the missing cell.
		if (fillet > 0.0 && region_at(cell + dir) == region) {
			return length(vec2(d.x + fillet, max(fillet - d.y, 0.0))) - fillet;
		}
		return d.x;
	}
	if (region_at(cell + dir) != region) {
		return length(edge + fillet) - fillet;
	}
	return 1.0;
}

float glass_edge(ivec2 cell, int region, vec2 local) {
	return glass_edge(cell, region, local, 0.18, 0.0);
}

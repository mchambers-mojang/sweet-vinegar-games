// Distance to the whole connected region. The including shader provides
// region_at(), returning -1 outside the board.
float glass_edge(ivec2 cell, int region, vec2 local) {
	ivec2 dir = ivec2(sign(local - 0.5));
	vec2 edge = min(local, 1.0 - local);
	bool horizontal = region_at(cell + ivec2(dir.x, 0)) != region;
	bool vertical = region_at(cell + ivec2(0, dir.y)) != region;
	if (horizontal && vertical) {
		vec2 d = 0.18 - edge;
		return 0.18 - length(max(d, 0.0)) - min(max(d.x, d.y), 0.0);
	}
	if (horizontal) {
		return edge.x;
	}
	if (vertical) {
		return edge.y;
	}
	if (region_at(cell + dir) != region) {
		return length(edge);
	}
	return 1.0;
}

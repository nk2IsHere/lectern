// The radius of the light of a beam at the place [p]. A beam is as wide as [wide]
// at its lower end [from] and narrows towards its upper one, from which it
// shines.
float beamRadius(vec3 from, vec3 way, vec3 p, float wide) {
  return wide * (1.0 - clamp(dot(p - from, way) / max(dot(way, way), 0.0001), 0.0, 1.0));
}

// The point of a column of light from [from] along [way] whose light a place
// [p] of a side [side] takes. A wall takes the nearest one. The nearest point to
// a floor is in the floor itself, thus it takes one as high above as it is away,
// which has about the mean direction of the light of the whole column.
vec3 beamPoint(vec3 from, vec3 way, vec3 p, vec3 side) {
  float size = max(length(way), 0.001);
  vec3 axis = way / size, d = p - from;
  float along = dot(d, axis), away = length(d - along * axis);
  return from + axis * clamp(along + away * dot(side, axis), 0.0, size);
}

part of 'emitter.dart';

/// An emitter's live particles, one typed list per field of [Particle]:
/// particle i is at index i of each list, its vectors at i times their
/// size. The vectors keep vector_math's float32 storage, so every step on
/// them rounds as the same step on a [Vector3] does.
final class _ParticleStore {
  int length = 0;
  Float32List position = Float32List(0), velocity = Float32List(0);
  Float32List color = Float32List(0), size = Float32List(0);
  Float64List maxSize = Float64List(0), life = Float64List(0);
  Float64List age = Float64List(0), rotation = Float64List(0);
  Float64List rotationSpeed = Float64List(0), frameRate = Float64List(0);
  Int32List animation = Int32List(0), frameStart = Int32List(0);
  Int32List frameCount = Int32List(0), hold = Int32List(0);
  Uint8List fresh = Uint8List(0);

  /// Appends [q]'s values.
  void add(Particle q) {
    if (length == life.length) _grow(math.max(16, length * 2));
    final i = length++;
    position.setRange(i * 3, i * 3 + 3, q.position.storage);
    velocity.setRange(i * 3, i * 3 + 3, q.velocity.storage);
    color.setRange(i * 4, i * 4 + 4, q.color.storage);
    size.setRange(i * 2, i * 2 + 2, q.size.storage);
    maxSize[i] = q.maxSize;
    life[i] = q.life;
    age[i] = q.age;
    rotation[i] = q.rotation;
    rotationSpeed[i] = q.rotationSpeed;
    frameRate[i] = q.frameRate;
    animation[i] = q.animation;
    frameStart[i] = q.frameStart;
    frameCount[i] = q.frameCount;
    hold[i] = q.hold;
    fresh[i] = q.fresh ? 1 : 0;
  }

  /// Removes particle [i]: the last one takes its place.
  void removeSwap(int i) {
    final last = --length;
    if (i == last) return;
    position.setRange(i * 3, i * 3 + 3, position, last * 3);
    velocity.setRange(i * 3, i * 3 + 3, velocity, last * 3);
    color.setRange(i * 4, i * 4 + 4, color, last * 4);
    size.setRange(i * 2, i * 2 + 2, size, last * 2);
    maxSize[i] = maxSize[last];
    life[i] = life[last];
    age[i] = age[last];
    rotation[i] = rotation[last];
    rotationSpeed[i] = rotationSpeed[last];
    frameRate[i] = frameRate[last];
    animation[i] = animation[last];
    frameStart[i] = frameStart[last];
    frameCount[i] = frameCount[last];
    hold[i] = hold[last];
    fresh[i] = fresh[last];
  }

  // alloc-cold: a bucket that outgrew its lists
  void _grow(int n) {
    Float32List f32(Float32List a, int k) => Float32List(n * k)..setAll(0, a);
    Float64List f64(Float64List a) => Float64List(n)..setAll(0, a);
    Int32List i32(Int32List a) => Int32List(n)..setAll(0, a);
    position = f32(position, 3);
    velocity = f32(velocity, 3);
    color = f32(color, 4);
    size = f32(size, 2);
    maxSize = f64(maxSize);
    life = f64(life);
    age = f64(age);
    rotation = f64(rotation);
    rotationSpeed = f64(rotationSpeed);
    frameRate = f64(frameRate);
    animation = i32(animation);
    frameStart = i32(frameStart);
    frameCount = i32(frameCount);
    hold = i32(hold);
    fresh = Uint8List(n)..setAll(0, fresh);
  }

  // alloc-cold: tests and diagnostics
  /// Particle [i] as a new [Particle].
  Particle at(int i) =>
      Particle(
          position: Vector3.array(position, i * 3),
          velocity: Vector3.array(velocity, i * 3),
          color: Vector4.array(color, i * 4),
          size: Vector2.array(size, i * 2),
          life: life[i],
          age: age[i],
          rotation: rotation[i],
          rotationSpeed: rotationSpeed[i],
          animation: animation[i],
          frameStart: frameStart[i],
          frameCount: frameCount[i],
          frameRate: frameRate[i],
        )
        ..hold = hold[i]
        ..fresh = fresh[i] != 0;
}

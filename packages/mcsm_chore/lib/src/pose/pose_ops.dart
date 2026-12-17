// The records of an agent's mix in the pose store's Binding.ops pool. Each
// record has [opWords] float64 words, the op, the layer and six arguments.
// The doc of each op lists its words by number.

/// The words of one record.
const opWords = 8;

/// Samples a plan into a layer. 1 layer, 2 plan row, 3 time, 4 weight,
/// 5 priority, 6 additive mix, 7 the first hint times 4 plus 1 when the
/// additive mask's identity entries are left out and plus 2 when word 3 is
/// a binding's clock entity, whose `Weight` gives the time, the weight and
/// the additive mix.
const opSample = 1.0;

/// Adds a literal value to one joint of a layer. 1 layer, 2 joint, 3 the
/// value's record in Binding.values times 2 plus 1 for an additive entry,
/// 4 weight, 5 priority, 6 additive mix, 7 mask weight.
const opEntry = 2.0;

/// Mixes each joint of a child layer into its parent. 1 parent, 2 child,
/// 3 mask row or -1, 4 outer additive mix, 5 priority, 6 mask scale, 7 a
/// binding's clock entity plus 1, whose `Weight` gives words 4 and 6, or 0.
const opMerge = 3.0;

/// Notes a child layer that a nested chore's mask covers. 1 the child.
const opCovered = 4.0;

/// Adds the identity entries of a nested chore's mask on the joints that its
/// noted layers leave out. 1 layer, 2 mask row or -1, 3 additive mix,
/// 4 the resource's weight, 5 priority, 6 a binding's clock entity plus 1,
/// whose `Weight` gives words 3 and 4, or 0.
const opCover = 5.0;

/// Starts a blend graph's sums. 1 layer, 4 weight, 5 priority.
const opBlend = 6.0;

/// Adds one blend entry's samples to the sums. 2 plan row, 3 time,
/// 4 weight, 7 the first hint times 4.
const opBlendEntry = 7.0;

/// Adds the blend's normalised sums to its layer. 1 layer.
const opBlendEnd = 8.0;

/// Finishes a layer into the agent's pose. 1 layer or -1, 2 pose range,
/// 3 absolute range, 4 last pose range or -1, 5 last absolute range or -1,
/// 6 flags ([finishHold], [finishHoldsRoot], [finishSkip]) plus 8 times the
/// mesh joints' row plus 1, 7 the first look's record in Binding.values
/// times 65536 plus the count of looks.
const opFinish = 9.0;

const finishHold = 1;
const finishHoldsRoot = 2;
const finishSkip = 4;

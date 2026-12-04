// The features of an effect, read the same way in each tier. A static
// feature is a define of its value and a specialized one a constant of the
// pipeline, or a constant of the program when the cook compiles the
// constants as defines. A flag is a bit of the draw's flag word, tested
// with FLAG and the bit the cook defines as <NAME>_BIT.
#define FEATURE(X) ((X) != 0.0)
#define FLAG(word, X) (((word) & X##_BIT) != 0u)

#pragma once

#include "StarMovementController.hpp"
#include "StarPlatformerAStarTypes.hpp"
#include "StarAnchorableEntity.hpp"
#include "StarGameTimers.hpp"

namespace Star {

STAR_EXCEPTION(ActorMovementControllerException, MovementControllerException);

STAR_CLASS(ActorMovementController);
STAR_CLASS(PathController);

struct ActorJumpProfile {
  ActorJumpProfile();
  ActorJumpProfile(Json const& config);

  Json toJson() const;

  ActorJumpProfile merge(ActorJumpProfile const& rhs) const;

  Maybe<float> jumpSpeed;
  Maybe<float> jumpControlForce;
  Maybe<float> jumpInitialPercentage;

  // If this is greater than 0.0, jump hold time is limited by this factor.
  Maybe<float> jumpHoldTime;
  // If this is greater than 0.0, then the total jump time for *all jumps in a
  // multi jump set* is limited by this factor.
  Maybe<float> jumpTotalHoldTime;

  Maybe<bool> multiJump;
  Maybe<float> reJumpDelay;
  Maybe<bool> autoJump;
  Maybe<bool> collisionCancelled;

  // "Clean" jump extensions (doc/combat/movement.md).  All unset by default,
  // which keeps the vanilla behaviour.

  // Seconds after leaving the ground (without jumping) during which a ground
  // jump is still allowed.  When set, this replaces the ground movement
  // sustain timer as the jump eligibility rule, and jumps cancel any downward
  // velocity first so a late jump is as high as a normal one.
  Maybe<float> coyoteTime;
  // Seconds a jump press that could not start a jump is remembered; the jump
  // fires as soon as jumping becomes possible (landing, end of suppression).
  Maybe<float> jumpBufferTime;
  // When the jump control is released while still rising from a jump, the
  // vertical velocity is multiplied by this once (variable jump height).
  Maybe<float> jumpReleaseVelocityFactor;
};

DataStream& operator>>(DataStream& ds, ActorJumpProfile& movementParameters);
DataStream& operator<<(DataStream& ds, ActorJumpProfile const& movementParameters);

// A not-quite superset of MovementParameters, with some fields from
// MovementParameters ignored because they make no sense, and other fields
// expanded out to different cases based on Actor specific things.
struct ActorMovementParameters {
  // Load sensible defaults from a config file.
  static ActorMovementParameters sensibleDefaults();

  // Construct parameters from config with only those specified in the config
  // set, if any.
  explicit ActorMovementParameters(Json const& config = Json());

  Json toJson() const;

  // Merge the given set of movement parameters on top of this one, with any
  // set parameters in rhs overwriting the ones in this set.
  ActorMovementParameters merge(ActorMovementParameters const& rhs) const;

  Maybe<float> mass;
  Maybe<float> gravityMultiplier;
  Maybe<float> liquidBuoyancy;
  Maybe<float> airBuoyancy;
  Maybe<float> bounceFactor;
  Maybe<bool> stopOnFirstBounce;
  Maybe<bool> enableSurfaceSlopeCorrection;
  Maybe<float> slopeSlidingFactor;
  Maybe<float> maxMovementPerStep;
  Maybe<float> maximumCorrection;
  Maybe<float> speedLimit;

  Maybe<PolyF> standingPoly;
  Maybe<PolyF> crouchingPoly;

  Maybe<bool> stickyCollision;
  Maybe<float> stickyForce;

  Maybe<float> walkSpeed;
  Maybe<float> runSpeed;
  Maybe<float> flySpeed;

  Maybe<float> airFriction;
  Maybe<float> liquidFriction;

  Maybe<float> minimumLiquidPercentage;
  Maybe<float> liquidImpedance;

  Maybe<float> normalGroundFriction;
  Maybe<float> ambulatingGroundFriction;

  Maybe<float> groundForce;
  Maybe<float> airForce;
  Maybe<float> liquidForce;

  ActorJumpProfile airJumpProfile;
  ActorJumpProfile liquidJumpProfile;

  Maybe<float> fallStatusSpeedMin;
  Maybe<int> fallThroughSustainFrames;
  Maybe<float> maximumPlatformCorrection;
  Maybe<float> maximumPlatformCorrectionVelocityFactor;

  Maybe<StringSet> physicsEffectCategories;

  Maybe<float> groundMovementMinimumSustain;
  Maybe<float> groundMovementMaximumSustain;
  Maybe<float> groundMovementCheckDistance;

  Maybe<bool> collisionEnabled;
  Maybe<bool> frictionEnabled;
  Maybe<bool> gravityEnabled;

  Maybe<float> pathExploreRate;

  // "Clean" movement extensions (doc/combat/movement.md).  All unset by
  // default, which keeps the vanilla force / friction based behaviour.

  // Horizontal accelerations in tiles/s^2 (independent of mass).  The ground
  // model is active when groundAcceleration is set, the air model when
  // airAcceleration is set.  Deceleration (no input, or faster than the
  // target) defaults to the acceleration, turn-around (input against the
  // current velocity) defaults to the larger of the two.
  Maybe<float> groundAcceleration;
  Maybe<float> groundDeceleration;
  Maybe<float> groundTurnAcceleration;
  Maybe<float> airAcceleration;
  Maybe<float> airDeceleration;
  Maybe<float> airTurnAcceleration;

  // Gravity factor while airborne and moving down.
  Maybe<float> fallGravityFactor;
  // If set, fallGravityFactor only applies while falling slower than this
  // (tiles/s); beyond it gravity is scaled by terminalGravityFactor (default
  // 1.0) instead.  Lets a jump come down fast without long falls reaching
  // damaging speeds sooner than they would under plain gravity.
  Maybe<float> fastFallSpeed;
  Maybe<float> terminalGravityFactor;
  // Gravity factor while airborne, jump is held and the vertical speed is
  // below apexHangSpeedThreshold (tiles/s).
  Maybe<float> apexHangGravityFactor;
  Maybe<float> apexHangSpeedThreshold;
  // Gravity does not accelerate the actor beyond this downward speed.
  Maybe<float> maxFallSpeed;
  // Maximum sideways nudge (tiles) applied when rising into a ceiling corner
  // that would otherwise stop the jump.
  Maybe<float> ceilingCornerCorrection;
};

DataStream& operator>>(DataStream& ds, ActorMovementParameters& movementParameters);
DataStream& operator<<(DataStream& ds, ActorMovementParameters const& movementParameters);

// A set of normalized values that act as "modifiers" or "bonuses" to movement,
// and can be combined sensibly.  A modifier of 0.0 represents a 0% change, a
// modifier of 0.2 represents a 20% increase, and a modifier of -0.2 represents
// a 20% decrease.  Also includes some flags that disable functionality
// combined with logical OR.
struct ActorMovementModifiers {
  explicit ActorMovementModifiers(Json const& config = Json());

  Json toJson() const;

  // Combines each modifier value through addition.
  ActorMovementModifiers combine(ActorMovementModifiers const& rhs) const;

  float groundMovementModifier;
  float liquidMovementModifier;
  float speedModifier;
  float airJumpModifier;
  float liquidJumpModifier;

  bool runningSuppressed;
  bool jumpingSuppressed;
  // Suppresses left, right, down, crouch, jump, and fly controls
  bool movementSuppressed;
  bool facingSuppressed;
};

DataStream& operator>>(DataStream& ds, ActorMovementModifiers& movementModifiers);
DataStream& operator<<(DataStream& ds, ActorMovementModifiers const& movementModifiers);

class ActorMovementController : public virtual MovementController {
public:
  // Constructs an ActorMovementController with parameters loaded from sensible
  // defaults, and the given parameters (if any) applied on top of them.
  explicit ActorMovementController(ActorMovementParameters const& parameters = ActorMovementParameters());

  // Currently active parameters.
  ActorMovementParameters const& baseParameters() const;

  // Apply any set parameters from the given set on top of the current set.
  void updateBaseParameters(ActorMovementParameters const& parameters);

  // Reset the parameters from the sensible defaults, and apply the given
  // parameters (if any) on top of them.
  void resetBaseParameters(ActorMovementParameters const& parameters = ActorMovementParameters());

  // Currently active modifiers.
  ActorMovementModifiers const& baseModifiers() const;

  // Combine the given modifiers with the already active modifiers.
  void updateBaseModifiers(ActorMovementModifiers const& modifiers);

  // Reset all modifiers to the given values
  void resetBaseModifiers(ActorMovementModifiers const& modifiers = ActorMovementModifiers());

  // Stores and loads position, velocity, rotation, movingDirection,
  // facingDirection, and crouching
  Json storeState() const;
  void loadState(Json const& state);

  // Optionaly anchor this ActorMovementController to the given
  // AnchorableEntity.  position, rotation, and facing direction will be set
  // based on the entity anchor alone every tick, and on slaved
  // ActorMovementControllers it will be updated based on the actual slave-side
  // AnchorableEntity state.
  void setAnchorState(EntityAnchorState anchorState);
  void resetAnchorState();
  Maybe<EntityAnchorState> anchorState() const;
  EntityAnchorConstPtr entityAnchor() const;

  // ActorMovementController position and rotation honor the entity anchor, if
  // an anchor is set.
  Vec2F position() const override;
  float rotation() const override;

  bool walking() const;
  bool running() const;
  Direction movingDirection() const;
  Direction facingDirection() const;
  bool crouching() const;
  bool flying() const;
  bool falling() const;
  bool canJump() const;
  bool jumping() const;
  // Slightly different than onGround, in that this is sustained for a few
  // extra frames of movement before it becomes false.
  bool groundMovement() const;
  bool liquidMovement() const;
  bool pathfinding() const;

  // Seconds since this controller was last on the ground, 0.0 while on the
  // ground or anchored.  Master side only.
  float airTime() const;
  // Seconds spent on the ground since the last landing, 0.0 while airborne.
  // Master side only.
  float groundTime() const;
  // True while a jump press is remembered by jumpBufferTime and has not yet
  // been turned into a jump.  Master side only.
  bool jumpBuffered() const;

  // Basic direct physics controls that can be called multiple times per
  // update and will be combined.
  void controlRotation(float rotationRate);
  void controlAcceleration(Vec2F const& acceleration);
  void controlForce(Vec2F const& force);
  void controlApproachVelocity(Vec2F const& targetVelocity, float maxControlForce);
  void controlApproachVelocityAlongAngle(float angle, float targetVelocity, float maxControlForce, bool positiveOnly = false);
  void controlApproachXVelocity(float targetXVelocity, float maxControlForce);
  void controlApproachYVelocity(float targetYVelocity, float maxControlForce);

  // Apply ActorMovementParameters / ActorMovementModifiers only as long as
  // the controls are active.  Can be called multiple times per update and
  // will be combined.
  void controlParameters(ActorMovementParameters const& parameters);
  void controlModifiers(ActorMovementModifiers const& modifiers);

  // Higher level movement controls that use forces defined in the
  // ActorMovementParameters.  Calling more than once per update will override
  // previous calls.
  void controlMove(Direction direction, bool run = true);
  void controlFace(Direction direction);
  void controlDown();
  void controlCrouch();
  void controlJump(bool jumpEvenIfUnable = false);
  void controlFly(Vec2F const& velocity);

  Maybe<pair<Vec2F, bool>> pathMove(Vec2F const& pathPosition, bool run = false, Maybe<PlatformerAStar::Parameters> const& parameters = {});
  Maybe<pair<Vec2F, bool>> controlPathMove(Vec2F const& pathPosition, bool run = false, Maybe<PlatformerAStar::Parameters> const& parameters = {});

  // Used for user controller input.
  void setMoveSpeedMultiplier(float multiplier = 1.0f);

  // Clears all control data.
  void clearControls();

  // Integrates the ActorMovementController and applies all
  // the control data and clears it for the next step.
  void tickMaster(float dt);

  void tickSlave(float dt);


private:
  struct ApproachVelocityCommand {
    Vec2F targetVelocity;
    float maxControlForce;
  };

  struct ApproachVelocityAlongAngleCommand {
    float alongAngle;
    float targetVelocity;
    float maxControlForce;
    bool positiveOnly;
  };

  void applyMCParameters(ActorMovementParameters const& parameters);

  // Whether a ground jump may start: coyote time if the profile has it,
  // otherwise the vanilla ground movement sustain.
  bool groundJumpAvailable(ActorJumpProfile const& jumpProfile) const;

  // Vanilla horizontal walking / running: approach the target velocity with
  // groundForce / airForce / liquidForce, never slowing down.
  void ambulateWithForces(ActorMovementParameters const& parameters, ActorMovementModifiers const& modifiers);
  // "Clean" horizontal movement: separate acceleration, deceleration and
  // turn-around rates, see doc/combat/movement.md.
  void ambulateWithAccelerations(ActorMovementParameters const& parameters, ActorMovementModifiers const& modifiers, bool grounded);
  // Gravity factor for this tick from fallGravityFactor / apexHang*.
  float airborneGravityFactor(ActorMovementParameters const& parameters, bool jumpHeld) const;
  // Nudges the body sideways if it is about to bump a ceiling corner.
  void correctCeilingCorner(float maxCorrection, float dt);
  void doSetAnchorState(Maybe<EntityAnchorState> anchorState);

  ActorMovementParameters m_baseParameters;
  ActorMovementModifiers m_baseModifiers;

  // State data

  NetElementBool m_walking;
  NetElementBool m_running;
  NetElementEnum<Direction> m_movingDirection;
  NetElementEnum<Direction> m_facingDirection;
  NetElementBool m_crouching;
  NetElementBool m_flying;
  NetElementBool m_falling;
  NetElementBool m_canJump;
  NetElementBool m_jumping;
  NetElementBool m_groundMovement;
  NetElementBool m_liquidMovement;
  NetElementData<Maybe<EntityAnchorState>> m_anchorState;
  EntityAnchorConstPtr m_entityAnchor;

  // Command data

  float m_controlRotationRate;
  Vec2F m_controlAcceleration;
  Vec2F m_controlForce;
  List<ApproachVelocityCommand> m_controlApproachVelocities;
  List<ApproachVelocityAlongAngleCommand> m_controlApproachVelocityAlongAngles;

  Maybe<Direction> m_controlMove;
  Maybe<Direction> m_controlFace;
  bool m_controlRun;
  bool m_controlCrouch;
  bool m_controlDown;
  bool m_controlJump;
  bool m_controlJumpAnyway;

  Maybe<Vec2F> m_controlFly;

  Maybe<pair<Vec2F, bool>> m_controlPathMove;
  Maybe<pair<Vec2F, bool>> m_pathMoveResult;
  PathControllerPtr m_pathController;

  ActorMovementParameters m_controlParameters;
  ActorMovementModifiers m_controlModifiers;

  // Internal state data

  int m_fallThroughSustain;
  bool m_lastControlJump;
  // Like m_lastControlJump, but before suppression by modifiers is applied
  bool m_lastRawControlJump;
  bool m_lastControlDown;
  float m_moveSpeedMultiplier;

  GameTimer m_reJumpTimer;
  Maybe<GameTimer> m_jumpHoldTimer;
  GameTimer m_groundMovementSustainTimer;

  // Target horizontal velocity for walking / running
  float m_targetHorizontalAmbulatingVelocity;

  // State for the "clean" movement extensions

  float m_airTime;
  float m_groundTime;
  // No ground jump has been made since last standing on the ground, so a
  // coyote jump is still available.
  bool m_coyoteAvailable;
  // Remaining time a buffered jump press stays valid, <= 0 when none.
  float m_jumpBufferTimer;
  // Still rising from a jump that has not been cut short by releasing jump.
  bool m_jumpAscent;
  // Moving faster than ambulation allows (dash, knockback, launch); passive
  // deceleration is left to friction until the actor is back in control.
  bool m_carryingMomentum;
  // Factor applied to gravityMultiplier in applyMCParameters.
  float m_gravityFactor;
};

class PathController {
public:
  PathController(World* world);

  PlatformerAStar::Parameters const& parameters();
  void setParameters(PlatformerAStar::Parameters const& parameters);
  void reset();
  bool pathfinding() const;
  Maybe<Vec2F> targetPosition() const;
  Maybe<Direction> facing() const;
  Maybe<PlatformerAStar::Action> curAction() const;

  // return true for reaching goal, false for failing to find path, nothing for running
  Maybe<bool> findPath(ActorMovementController& movementController, Vec2F const& targetPosition);
  Maybe<bool> move(ActorMovementController& movementController, ActorMovementParameters const& parameters, ActorMovementModifiers const& modifiers, bool run, float dt);
private:
  bool validateEdge(ActorMovementController& movementController, PlatformerAStar::Edge const& edge);
  bool movingCollision(ActorMovementController& movementController, PolyF const& collisionPoly);

private:
  bool onGround(ActorMovementController const& movementController, Vec2F const& position, CollisionSet const& collisionSet) const;

  World* m_world;
  PlatformerAStar::Parameters m_parameters;

  Maybe<Vec2F> m_startPosition;
  Maybe<Vec2F> m_targetPosition;
  PlatformerAStar::PathFinderPtr m_pathFinder;

  Maybe<Direction> m_controlFace;

  size_t m_edgeIndex;
  float m_edgeTimer;
  Maybe<PlatformerAStar::Path> m_path;
};

}

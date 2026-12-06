# sbtest_tool: headless test driver (asset validation, Lua syntax check, world sim).
# See testing/DESIGN.md and testing/docs/sim.md. Linked like game_tests.
INCLUDE_DIRECTORIES (
    ${STAR_EXTERN_INCLUDES}
    ${STAR_CORE_INCLUDES}
    ${STAR_BASE_INCLUDES}
    ${STAR_PLATFORM_INCLUDES}
    ${STAR_GAME_INCLUDES}
  )

SET (sbtest_tool_SOURCES
      sbtest_tool.cpp
      SbtestCommon.cpp
      SbtestValidate.cpp
      SbtestLuaCheck.cpp
      SbtestSim.cpp
    )

ADD_EXECUTABLE (sbtest_tool
  $<TARGET_OBJECTS:star_extern> $<TARGET_OBJECTS:star_core> $<TARGET_OBJECTS:star_base> $<TARGET_OBJECTS:star_game>
  ${sbtest_tool_SOURCES})
TARGET_LINK_LIBRARIES (sbtest_tool ${STAR_EXT_LIBS})

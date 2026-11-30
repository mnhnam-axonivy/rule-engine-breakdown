package com.axonivy.utils.rule.engine;

import com.axonivy.utils.rule.engine.engine.DmnEngine;
import com.axonivy.utils.rule.engine.engine.RuleEngineClient;

/**
 * Java API of the Axon Ivy Rules Engine.
 * <p>Decisions are evaluated by the DMN engine of the Kogito JIT executor, in this JVM, see
 * {@link RuleEngineClient}.</p>
 */
public final class RuleEngine {

  private static volatile DmnEngine engine;

  private RuleEngine() {}

  /** @return a client of the DMN engine, with the timeout of the variable <code>RuleEngine.TimeoutSeconds</code> */
  public static RuleEngineClient client() {
    return client(RuleEngineConfig.fromVariables());
  }

  public static RuleEngineClient client(RuleEngineConfig config) {
    return RuleEngineClient.builder().engine(engine).timeout(config.timeout()).build();
  }

  /** Replaces the DMN engine of {@link #client()}, e.g. by a stand-in in tests; null for the default one. */
  public static void engine(DmnEngine replacement) {
    engine = replacement;
  }
}

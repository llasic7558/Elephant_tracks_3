package veroy.research.et2.javassist;

public class InstrumentFlag extends ThreadLocal<Boolean>
{
    // Hertz-Berger mode: enables explicit memory management instrumentation
    public static final boolean HERTZ_BERGER_MODE = 
        System.getProperty("hertzBerger", "false").equals("true");
    
    @Override protected Boolean initialValue() {
        return Boolean.FALSE;
    }
}

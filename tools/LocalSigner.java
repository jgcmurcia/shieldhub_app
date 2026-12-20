// Standalone offline helper for a PKCS12 keystore. No passwords in command arguments.
import com.android.apksig.ApkSigner;
import com.android.apksig.ApkVerifier;
import java.io.*;
import java.security.*;
import java.security.cert.X509Certificate;
import java.util.*;

public final class LocalSigner {
    public static void main(String[] args) throws Exception {
        if(args.length!=3) throw new IllegalArgumentException("unsigned.apk signed.apk release.p12");
        char[] pass=Objects.requireNonNull(System.getenv("TV_SIGN_PASS")).toCharArray();
        KeyStore store=KeyStore.getInstance("PKCS12");
        try (FileInputStream in=new FileInputStream(args[2])) {store.load(in,pass);}
        X509Certificate cert=(X509Certificate)store.getCertificate("shieldhub");
        PrivateKey key=(PrivateKey)store.getKey("shieldhub",pass);
        Arrays.fill(pass,'\0');
        var signing=new ApkSigner.SignerConfig.Builder("shieldhub",key,List.of(cert)).build();
        var out=new File(args[1]);
        new ApkSigner.Builder(List.of(signing)).setInputApk(new File(args[0])).setOutputApk(out)
            .setV1SigningEnabled(true).setV2SigningEnabled(true).setV3SigningEnabled(true)
            .setV4SigningEnabled(false).build().sign();
        var check=new ApkVerifier.Builder(out).build().verify();
        if (!check.isVerified() || !check.isVerifiedUsingV1Scheme() || !check.isVerifiedUsingV2Scheme()
                || !check.isVerifiedUsingV3Scheme() || !check.getSignerCertificates().equals(List.of(cert)))
            throw new SecurityException("APK verification failed: "+check.getErrors());
        System.out.println("Verified v1 + v2 + v3, SHA-256 "+HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(cert.getEncoded())));
    }
}

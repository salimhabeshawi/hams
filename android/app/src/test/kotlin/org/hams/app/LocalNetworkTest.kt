// SPDX-License-Identifier: GPL-3.0-or-later
package org.hams.app

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class LocalNetworkTest {
    @Test fun privateIpv4RangesAreAccepted() {
        assertTrue(LocalNetwork.isPrivateIpv4("10.0.0.1"))
        assertTrue(LocalNetwork.isPrivateIpv4("172.16.5.4"))
        assertTrue(LocalNetwork.isPrivateIpv4("192.168.43.1"))
        assertTrue(LocalNetwork.isPrivateIpv4("192.168.1.20"))
    }

    @Test fun publicLoopbackAndLinkLocalAreRejected() {
        assertFalse(LocalNetwork.isPrivateIpv4("8.8.8.8"))
        assertFalse(LocalNetwork.isPrivateIpv4("127.0.0.1"))
        assertFalse(LocalNetwork.isPrivateIpv4("172.32.0.1"))
        assertFalse(LocalNetwork.isPrivateIpv4("169.254.10.10"))
        assertFalse(LocalNetwork.isPrivateIpv4("not-an-ip"))
    }
}
